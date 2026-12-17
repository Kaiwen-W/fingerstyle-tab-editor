#!/usr/bin/env bash
# Build the app (Debug) and open it. Full build log: build/run.log
set -euo pipefail
cd "$(dirname "$0")/.."

log=build/run.log
mkdir -p build

xcodegen generate --quiet
if ! xcodebuild build \
    -project TabEditor.xcodeproj \
    -scheme TabEditor \
    -configuration Debug \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath build/DerivedData >"$log" 2>&1; then
    grep -E "error:" "$log" | grep -vE "DVT|CoreSimulator|CoreDevice" | tail -30 >&2 || true
    echo "Build FAILED. Full log: $log" >&2
    exit 1
fi
open build/DerivedData/Build/Products/Debug/TabEditor.app
echo "Opened TabEditor.app"
