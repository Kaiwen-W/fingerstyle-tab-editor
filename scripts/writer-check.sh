#!/usr/bin/env bash
# Files our writer produces must be readable by others. For every test file:
#   1. open, save unchanged: must be IDENTICAL to the original
#   2. open, apply the fixed test edits, save to out/written/
#   3. PyGuitarPro must read the edited file exactly as we do (MATCH)
#   4. MuseScore must open it
# Usage: scripts/writer-check.sh
set -euo pipefail
cd "$(dirname "$0")/.."

for source in gp5-examples/*.gp5 Fixtures/generated/*.gp5; do
    name=$(basename "$source")
    scripts/tabtool roundtrip "$source" --out "out/unchanged/$name" | sed "s|^|$source: |"
    scripts/tabtool roundtrip "$source" --out "out/written/$name" --edit >/dev/null
    scripts/compare.sh "out/written/$name"
    scripts/musescore-check.sh "out/written/$name" | sed -n 1p
done
echo "writer check passed"
