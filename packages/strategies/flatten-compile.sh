#!/usr/bin/env bash

flatten_compile() {
  local target_dir="${1:-${DEFAULT_FLATTEN_DIR:-$(pwd)}}"

  if [[ ! -d "$target_dir" ]]; then
    echo "Target directory '$target_dir' does not exist" >&2
    return 1
  fi

  (
    set -euo pipefail

    cd "$target_dir"

    export FOUNDRY_PROFILE=ci

    forge clean
    mkdir -p out/bugs-test out/bugs-test-artifactsa

    # Walk relevant directories recursively and process every .sol file
    for dir in src test scripts; do
      [[ -d "$dir" ]] || continue

      find "$dir" -type f -name '*.sol' -print0 | while IFS= read -r -d '' f; do
        echo "Processing: $f"

        # Keep directory context in the flattened artifact name to avoid collisions
        sanitized_path=${f//\//__}
        out_file="out/bugs-test/${sanitized_path}"

        forge flatten "$f" > "$out_file"
        forge compile "$out_file" --out out/bugs-test-artifacts --force
      done
    done
  )
}

SCRIPT_SOURCE="${BASH_SOURCE[0]:-$0}"
if [[ ! -f "$SCRIPT_SOURCE" ]]; then
  DEFAULT_FLATTEN_DIR="$(pwd)"
else
  DEFAULT_FLATTEN_DIR="$(cd "$(dirname "$SCRIPT_SOURCE")" && pwd)"
fi

if [[ "${BASH_SOURCE[0]:-}" == "$0" ]]; then
  flatten_compile "$@"
fi
