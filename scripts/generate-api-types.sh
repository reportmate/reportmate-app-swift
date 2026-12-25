#!/bin/bash
set -euo pipefail

# Writes the API types the app reads field names from, out of openapi/openapi.json
# (the spec of the API commit named in openapi/api-commit).
#
#   scripts/generate-api-types.sh           write them
#   scripts/generate-api-types.sh --check   fail if the committed ones differ

cd "$(dirname "${BASH_SOURCE[0]}")/.."

TARGET="Sources/ReportMateKit/API/Generated"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
OUT="$TARGET"
if [ "${1:-}" = "--check" ]; then
    OUT="$WORK/generated"
fi

# The spec writes a nullable field as anyOf of its type and "null", which the
# generator skips along with the field. Such a field is never required, so the
# type alone generates the same optional property.
jq 'walk(if type == "object" and (.anyOf | type) == "array" and (.anyOf | length) == 2
          and any(.anyOf[]; . == {"type": "null"})
        then del(.anyOf) + (.anyOf[] | select(. != {"type": "null"}))
        else . end)' openapi/openapi.json > "$WORK/openapi.json"

swift run --package-path openapi/generator --only-use-versions-from-resolved-file \
    swift-openapi-generator generate "$WORK/openapi.json" \
    --config openapi/config.yaml --output-directory "$OUT"

if [ "${1:-}" = "--check" ]; then
    diff -r "$TARGET" "$OUT" || {
        echo "The generated API types are out of date: run scripts/generate-api-types.sh" >&2
        exit 1
    }
fi
