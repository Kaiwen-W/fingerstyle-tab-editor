#!/usr/bin/env bash
# Build the app (Debug) and open it.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build.sh
open build/DerivedData/Build/Products/Debug/TabEditor.app
echo "Opened TabEditor.app"
