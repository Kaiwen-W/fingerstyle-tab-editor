#!/usr/bin/env bash
# Build the app and run its tests (regenerates the Xcode project first).
# Prints a one-line summary; on failure prints the errors. Full log: build/test-app.log
set -euo pipefail
cd "$(dirname "$0")/.."

log=build/test-app.log
bundle=build/app-tests.xcresult
mkdir -p build
rm -rf "$bundle"

xcodegen generate --quiet
if ! xcodebuild test \
    -project TabEditor.xcodeproj \
    -scheme TabEditor \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath build/DerivedData \
    -resultBundlePath "$bundle" >"$log" 2>&1; then
    grep -E "error:|✘|FAILED" "$log" | grep -vE "DVT|CoreSimulator|CoreDevice" | tail -30 >&2 || true
    echo "App tests FAILED. Full log: $log" >&2
    exit 1
fi

summary=$(xcrun xcresulttool get test-results summary --path "$bundle" --compact)
count() { grep -o "\"$1\":[0-9]*" <<<"$summary" | head -1 | cut -d: -f2; }
# A test run with several inputs counts once per input in passed/failed, once in the total.
echo "App tests: $(count passedTests) passed, $(count failedTests) failed, $(count skippedTests) skipped ($(count totalTestCount) tests; one with several inputs counts once per input)"
if [[ "$(count totalTestCount)" -eq 0 ]]; then
    echo "error: no app tests ran" >&2
    exit 1
fi
