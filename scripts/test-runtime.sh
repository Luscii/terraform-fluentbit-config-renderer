#!/usr/bin/env bash
# Test the rendered configuration in real Fluent Bit containers.
#
# Every directory in tests/runtime/ is a case:
#   case.tfvars     module input; the tail input reads /case/input.log
#   input.log       log lines fed to Fluent Bit
#   expected.jsonl  records Fluent Bit must emit on stdout, in order; at least one
#
#   firelens.conf   optional: makes it an ECS case (see below)
#   yaml-only       optional: the case uses processors or routes, which classic
#                   format does not have
#   *.conf          optional: other files the case refers to, in /case
#
# Each case runs in classic and YAML format on every image. A case passes when
# the emitted records equal expected.jsonl, and Fluent Bit logs no error and
# keeps running.
#
# Outputs write independently of each other. To show which one received a
# record, let each output add a field `output` with a processor; the records are
# sorted by that field, and keep their order within one output.
#
# An ECS case follows the startup on ECS instead: the AWS init image combines
# firelens.conf (the inputs and outputs FireLens generates) with the rendered
# classic files. It loads them from disk here and from S3 on ECS. YAML is left
# out, because the init image cannot load it.
#
# `--dry-run` is not used: Fluent Bit 4.x accepts broken parsers and unknown
# properties there, and only reports them when it starts.
#
# Usage:
#   ./scripts/test-runtime.sh                     # all cases
#   ./scripts/test-runtime.sh multiline-java      # selected cases
#   FLUENT_BIT_IMAGES="image:tag ..." ./scripts/test-runtime.sh
#
# Requires: terraform (initialized in the module root), docker, jq.

set -euo pipefail
exec </dev/null # nothing here may wait for input

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CASES_DIR="$ROOT/tests/runtime"
TIMEOUT_SECONDS="${TIMEOUT_SECONDS:-20}"
# 1. AWS for Fluent Bit 3.2.0 = Fluent Bit 4.2.2, for ECS tasks that still run it.
# 2. AWS for Fluent Bit 3.6.0 = Fluent Bit 5.2.1, the version for ECS (FireLens).
# 3. The current upstream release, to catch what the next upgrade would break.
# validate-skill.py checks the skill against the first two.
# The AWS images come from Docker Hub. public.ecr.aws has the same ones, but can
# refuse downloads from CI runners ("Data limit exceeded").
IMAGES="${FLUENT_BIT_IMAGES:-amazon/aws-for-fluent-bit:3.2.0 amazon/aws-for-fluent-bit:3.6.0 fluent/fluent-bit:5.2.2}"
ECS_INIT_IMAGES="${ECS_INIT_IMAGES:-amazon/aws-for-fluent-bit:init-3.2.0 amazon/aws-for-fluent-bit:init-3.6.0}"

WORK="$(mktemp -d)"
RUN_ID="fluentbit-test-$$"

cleanup() {
  local ids
  ids="$(docker ps -aq --filter "label=run=$RUN_ID" 2>/dev/null || true)"
  # shellcheck disable=SC2086 # one ID per word
  [ -z "$ids" ] || docker rm -f $ids >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

render() { # case
  local dir="$WORK/$1" output outputs="yaml_config:fluent-bit.yaml"
  mkdir -p "$dir"
  cp "$CASES_DIR/$1/input.log" "$dir/"
  # firelens.conf, and files the case itself refers to
  for conf in "$CASES_DIR/$1"/*.conf; do
    [ ! -e "$conf" ] || cp "$conf" "$dir/"
  done
  if ! terraform -chdir="$ROOT" apply -auto-approve -input=false -no-color -lock=false \
    -state="$dir/terraform.tfstate" -var-file="$CASES_DIR/$1/case.tfvars" >"$dir/terraform.log" 2>&1; then
    touch "$dir/render-failed"
    return 0
  fi
  [ -e "$CASES_DIR/$1/yaml-only" ] || outputs="classic_config:fluent-bit.conf classic_parsers_config:parsers.conf $outputs"
  for output in $outputs; do
    terraform -chdir="$ROOT" output -state="$dir/terraform.tfstate" -raw "${output%%:*}" >"$dir/${output##*:}"
  done
  # Containers may run as another user than the one that owns the temp dir.
  chmod -R a+rX "$dir"
}

normalize() { # keep `date` only when the case asserts on it; compare in ms
  local keep_date="$1"
  jq -cS -s --argjson keep "$keep_date" 'sort_by(.output)[] | if $keep and has("date") then .date |= (. * 1000 | round) else del(.date) end'
}

run_case() { # case format image result-file
  local case="$1" format="$2" image="$3" result="$4"
  local dir="$WORK/$1" expected="$CASES_DIR/$1/expected.jsonl" log="$4.log" id want keep_date waited=0 reason=""
  local entrypoint=(--entrypoint /fluent-bit/bin/fluent-bit) args
  case "$format" in
    yaml)
      args=("$image" -c /case/fluent-bit.yaml)
      ;;
    classic)
      args=("$image" -c /case/fluent-bit.conf)
      # Like the init image does: parsers go in with -R, not Parsers_File.
      [ ! -s "$dir/parsers.conf" ] || args=("$image" -R /case/parsers.conf -c /case/fluent-bit.conf)
      ;;
    ecs)
      entrypoint=(-v "$dir/firelens.conf:/fluent-bit/etc/fluent-bit.conf:ro")
      args=(
        -e aws_fluent_bit_init_file_1=/case/parsers.conf
        -e aws_fluent_bit_init_file_2=/case/fluent-bit.conf
        "$image"
      )
      ;;
  esac

  if ! id="$(docker run -d --label "run=$RUN_ID" -v "$dir:/case:ro" \
    "${entrypoint[@]}" "${args[@]}" 2>"$result.messages")"; then
    echo "FAIL container did not start" >"$result"
    return 0
  fi

  want="$(grep -c . "$expected")"
  while [ "$waited" -lt "$TIMEOUT_SECONDS" ]; do
    docker logs "$id" >"$log" 2>&1
    [ "$(grep -c '^{' "$log" || true)" -lt "$want" ] || break
    [ "$(docker inspect -f '{{.State.Running}}' "$id")" = true ] || break
    sleep 1
    waited=$((waited + 1))
  done
  sleep 2 # let records that should NOT be there arrive too
  # Checked last: it can also stop after it emitted the expected records.
  [ "$(docker inspect -f '{{.State.Running}}' "$id")" = true ] || reason="Fluent Bit stopped"
  docker logs "$id" >"$log" 2>&1
  docker rm -f "$id" >/dev/null

  # The time of a record is its own `date`, not one in a nested field.
  keep_date="$(jq -s 'any(has("date"))' "$expected")"
  normalize "$keep_date" <"$expected" >"$result.expected"
  { grep '^{' "$log" || true; } | normalize "$keep_date" >"$result.actual"

  # Only Fluent Bit's own messages: a record can contain "[error]" too.
  grep -v '^{' "$log" >"$result.messages" || true
  ! grep -qE '\[ ?error\]' "$result.messages" || reason="${reason:+$reason; }Fluent Bit logged an error"
  diff -u "$result.expected" "$result.actual" >"$result.diff" || reason="${reason:+$reason; }records differ"
  if [ -n "$reason" ]; then echo "FAIL $reason" >"$result"; else echo "PASS" >"$result"; fi
}

if [ "$#" -gt 0 ]; then
  CASES="$*"
else
  CASES="$(cd "$CASES_DIR" && for d in */; do echo "${d%/}"; done)"
fi

# Without an expected record, a case also passes when Fluent Bit reads nothing.
for case in $CASES; do
  if ! grep -q . "$CASES_DIR/$case/expected.jsonl"; then
    echo "$case: expected.jsonl needs at least one record. To test that records are dropped, add a line that is kept." >&2
    exit 1
  fi
done

result_file() { # case format image
  echo "$WORK/$1/result.$2.$(echo "$3" | tr '/:' '__')"
}

# Lines of "case format image".
RUNS="$(
  for case in $CASES; do
    if [ -e "$CASES_DIR/$case/firelens.conf" ]; then
      for image in $ECS_INIT_IMAGES; do
        echo "$case ecs $image"
      done
    else
      for image in $IMAGES; do
        [ -e "$CASES_DIR/$case/yaml-only" ] || echo "$case classic $image"
        echo "$case yaml $image"
      done
    fi
  done
)"

while read -r image; do
  docker image inspect "$image" >/dev/null 2>&1 || docker pull -q "$image" >/dev/null &
done < <(echo "$RUNS" | cut -d' ' -f3 | sort -u)
for case in $CASES; do render "$case" & done
wait

# A batch of containers at a time, to keep small CI runners responsive.
batch=0
while read -r case format image; do
  [ ! -e "$WORK/$case/render-failed" ] || continue
  run_case "$case" "$format" "$image" "$(result_file "$case" "$format" "$image")" &
  batch=$((batch + 1))
  [ $((batch % 16)) -ne 0 ] || wait
done <<<"$RUNS"
wait

passed=0
failed=0
while read -r case format image; do
  result="$(result_file "$case" "$format" "$image")"
  # A missing or empty result is a failure, never a silent pass.
  verdict="$(cat "$result" 2>/dev/null || true)"
  if [ -e "$WORK/$case/render-failed" ]; then
    verdict="FAIL Terraform could not render it"
  fi
  printf '%s: %s [%s, %s]\n' "${verdict:-FAIL no result}" "$case" "$format" "$image"
  if [ "$verdict" = PASS ]; then
    passed=$((passed + 1))
    continue
  fi
  failed=$((failed + 1))
  if [ -e "$WORK/$case/render-failed" ]; then
    { grep -A8 'Error:' "$WORK/$case/terraform.log" || true; } | sed 's/^/    /'
  else
    # The first two lines of the diff only name temp files.
    sed '1,2d; s/^/    /' "$result.diff" 2>/dev/null || true
    # Without a message of Fluent Bit itself, the end of the log says why it isn't running.
    { grep -m 5 -E '\[ ?(error|warn)\]' "$result.messages" ||
      { [[ "$verdict" != *"not start"* && "$verdict" != *stopped* ]] || tail -n 5 "$result.messages"; }; } 2>/dev/null | sed 's/^/    /'
  fi
done <<<"$RUNS"

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ] && [ "$passed" -gt 0 ]
