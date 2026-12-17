#!/usr/bin/env bash
# Build the app and save a PNG of its window, without showing it on screen.
# Usage: scripts/app-screenshot.sh <out.png> [light|dark]   (default: light)
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "usage: scripts/app-screenshot.sh <out.png> [light|dark]" >&2
    exit 2
fi
appearance=${2:-light}
mkdir -p "$(dirname "$1")"
out="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
rm -f "$out"

scripts/build.sh
build/DerivedData/Build/Products/Debug/TabEditor.app/Contents/MacOS/TabEditor \
    --screenshot "$out" --appearance "$appearance" 2> >(grep -v remoteObjectProxy >&2)

if [[ ! -s "$out" ]]; then
    echo "error: no screenshot was written" >&2
    exit 1
fi
size=$(sips -g pixelWidth -g pixelHeight "$out" | awk '/pixel/ {print $2}' | paste -sd x -)
echo "Saved $out ($size px, $appearance)"
