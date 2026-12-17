#!/usr/bin/env bash
# Run one engine test suite: scripts/test.sh [--release] <SuiteName>
# Fails if the name matches no tests, so a typo can't pass silently.
set -euo pipefail
cd "$(dirname "$0")/.."

config=debug
if [[ "${1:-}" == "--release" ]]; then
    config=release
    shift
fi
if [[ $# -ne 1 ]]; then
    echo "usage: scripts/test.sh [--release] <SuiteName>" >&2
    exit 2
fi

log=$(mktemp)
trap 'rm -f "$log"' EXIT
swift test --package-path Packages/TabKit -c "$config" --filter "$1" 2>&1 | tee "$log"
if grep -qE "No matching test cases were run|Test run with 0 tests" "$log"; then
    echo "error: no tests matched '$1'" >&2
    exit 1
fi
