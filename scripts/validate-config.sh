#!/usr/bin/env bash
# Validate a Fluent Bit configuration file against the Fluent Bit binary via Docker.
# Usage: ./scripts/validate-config.sh <config-file> [classic|yaml] [folder]
#
# Fluent Bit also gets the files next to the config file, because
# service.parsers_file can refer to one. When it does so with an absolute path,
# pass the folder in that path, such as /etc/logs for /etc/logs/parsers.conf.
#
# This is a dry run: it checks syntax and property names, not whether logs are
# processed as intended. Use scripts/test-runtime.sh for that.
#
# Exit codes:
#   0 = valid configuration
#   1 = invalid configuration or error

set -euo pipefail

CONFIG_FILE="${1:?Usage: $0 <config-file> [classic|yaml] [folder]}"
FORMAT="${2:-classic}"
FOLDER="${3:-/fluent-bit/etc}"

if [[ ! -f "$CONFIG_FILE" ]]; then
  echo "ERROR: Config file not found: $CONFIG_FILE" >&2
  exit 1
fi

SOURCE="$(cd "$(dirname "$CONFIG_FILE")" && pwd)"
CONFIG_NAME="$(basename "$CONFIG_FILE")"

case "$FORMAT" in
  classic)
    MOUNT_PATH="$FOLDER/fluent-bit.conf"
    ;;
  yaml)
    MOUNT_PATH="$FOLDER/fluent-bit.yaml"
    ;;
  *)
    echo "ERROR: Unknown format '$FORMAT'. Use 'classic' or 'yaml'." >&2
    exit 1
    ;;
esac

# File by file, to keep the image's own files in the folder.
MOUNTS=(-v "$SOURCE/$CONFIG_NAME:$MOUNT_PATH:ro")
for file in "$SOURCE"/*; do
  name="$(basename "$file")"
  if [[ -f "$file" && "$name" != "$CONFIG_NAME" && "$FOLDER/$name" != "$MOUNT_PATH" ]]; then
    MOUNTS+=(-v "$file:$FOLDER/$name:ro")
  fi
done

echo "Validating ${FORMAT} config: ${CONFIG_FILE}"
RESULT=0
docker run --rm \
  "${MOUNTS[@]}" \
  "${FLUENT_BIT_IMAGE:-fluent/fluent-bit:5.2.2}" \
  /fluent-bit/bin/fluent-bit -c "${MOUNT_PATH}" --dry-run || RESULT=$?

if [[ $RESULT -eq 0 ]]; then
  echo "PASS: Configuration is valid."
else
  echo "FAIL: Configuration is invalid." >&2
fi
exit $RESULT
