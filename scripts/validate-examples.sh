#!/usr/bin/env bash
# Check every example: Terraform can apply it (or its tests pass) and Fluent
# Bit accepts what it renders.
#
# Examples have real destinations such as CloudWatch, so they are checked with
# --dry-run instead of being started. Fluent Bit 5 is needed for that: version 4
# also accepts broken parsers and unknown properties in a dry run.
#
# An example with a tests/ directory creates cloud resources. It is not applied;
# its own (mocked) tests run instead. An example without a classic_config output
# is checked in YAML only.
#
# Usage: ./scripts/validate-examples.sh
# Requires: terraform, docker.

set -euo pipefail
exec </dev/null # nothing here may wait for input

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${FLUENT_BIT_IMAGE:-fluent/fluent-bit:5.2.2}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

dry_run() { # directory, fluent-bit arguments...
  local dir="$1"
  shift
  chmod -R a+rX "$dir"
  docker run --rm -v "$dir:/config:ro" "$IMAGE" /fluent-bit/bin/fluent-bit "$@" --dry-run
}

check_example() { # name
  local example="$ROOT/examples/$1" out="$WORK/$1" state="$WORK/$1.tfstate"
  mkdir -p "$out"
  terraform -chdir="$example" init -backend=false -input=false -no-color

  if [ -d "$example/tests" ]; then
    terraform -chdir="$example" test -no-color
    return
  fi

  terraform -chdir="$example" apply -auto-approve -input=false -no-color -state="$state"
  terraform -chdir="$example" output -state="$state" -raw yaml_config >"$out/fluent-bit.yaml"
  dry_run "$out" -c /config/fluent-bit.yaml
  grep -q '^output "classic_config"' "$example/outputs.tf" || return 0

  terraform -chdir="$example" output -state="$state" -raw classic_config >"$out/fluent-bit.conf"
  terraform -chdir="$example" output -state="$state" -raw classic_parsers_config >"$out/parsers.conf"
  if [ -s "$out/parsers.conf" ]; then
    dry_run "$out" -R /config/parsers.conf -c /config/fluent-bit.conf
  else
    dry_run "$out" -c /config/fluent-bit.conf
  fi
}

docker image inspect "$IMAGE" >/dev/null 2>&1 || docker pull -q "$IMAGE" >/dev/null

for dir in "$ROOT"/examples/*/; do
  name="$(basename "$dir")"
  (
    set +e
    # A subshell with its own -e: calling the function in a condition would
    # turn off -e inside it and hide a failing step.
    (set -e; check_example "$name") >"$WORK/$name.log" 2>&1
    echo $? >"$WORK/$name.status"
  ) &
done
wait

failed=0
for dir in "$ROOT"/examples/*/; do
  name="$(basename "$dir")"
  if [ "$(cat "$WORK/$name.status" 2>/dev/null)" = 0 ]; then
    echo "PASS: $name"
  else
    echo "FAIL: $name"
    sed 's/^/    /' "$WORK/$name.log"
    failed=1
  fi
done
exit "$failed"
