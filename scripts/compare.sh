#!/usr/bin/env bash
# Compare our reading of a GP5 file with PyGuitarPro's. Prints MATCH, or each difference.
# Only the parts our reader already covers are compared (listed in the output).
# Usage: scripts/compare.sh <file.gp5>
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -ne 1 ]]; then
    echo "usage: scripts/compare.sh <file.gp5>" >&2
    exit 2
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
scripts/tabtool json "$1" >"$work/ours.json"
scripts/pygp json "$1" >"$work/reference.json"
printf '%s: ' "$1"
scripts/pygp compare "$work/ours.json" "$work/reference.json"
