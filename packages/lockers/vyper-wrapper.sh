#!/bin/bash
# Wrapper to force istanbul EVM version for vyper 0.2.16
# When using --standard-json, inject evm_version into the JSON input

if [[ "$1" == "--version" ]]; then
    exec vyper --version
fi

if [[ "$1" == "--standard-json" ]]; then
    # Read JSON from stdin, inject evm_version, pipe to vyper
    python3 -c "
import sys, json
data = json.load(sys.stdin)
data['settings'] = data.get('settings', {})
data['settings']['evmVersion'] = 'istanbul'
json.dump(data, sys.stdout)
" | vyper --standard-json
else
    # Regular invocation - filter out --evm-version and use istanbul
    args=()
    skip_next=false
    for arg in "$@"; do
        if $skip_next; then
            skip_next=false
            continue
        fi
        if [[ "$arg" == "--evm-version" ]]; then
            skip_next=true
            continue
        fi
        if [[ "$arg" == --evm-version=* ]]; then
            continue
        fi
        args+=("$arg")
    done
    exec vyper --evm-version istanbul "${args[@]}"
fi
