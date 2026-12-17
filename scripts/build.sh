#!/usr/bin/env bash
# Build the app (Debug) quietly. Prints errors only on failure. Full log: build/build.log
# The app ends up at build/DerivedData/Build/Products/Debug/TabEditor.app
set -euo pipefail
cd "$(dirname "$0")/.."

log=build/build.log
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
