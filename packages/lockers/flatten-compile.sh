#!/usr/bin/env bash
set -euo pipefail

# Always run from repo root
# cd "$(dirname "$0")/.."

mkdir -p out/bugs-test out/bugs-test-artifacts

# Walk src recursively and process every .sol file
find src -type f -name '*.sol' -print0 | while IFS= read -r -d '' f; do
  echo "Processing: $f"

  out_file="out/bugs-test/$(basename "$f")"

  forge flatten "$f" > "$out_file"
  forge compile "$out_file" --out out/bugs-test-artifacts --force
done
