#!/usr/bin/env bash
# Build the app (Release) and install it as ~/Applications/Tab Editor.app, so Finder, Spotlight
# and "Open With" find it. Replaces an earlier copy of Tab Editor there (and nothing else).
# Full log: build/build-app.log
set -euo pipefail
cd "$(dirname "$0")/.."

log=build/build-app.log
dest="$HOME/Applications/Tab Editor.app"
bundle_id=local.tabeditor.TabEditor
mkdir -p build

# Never replace something that isn't our app.
if [[ -e "$dest" ]]; then
    existing=$(defaults read "$dest/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
    if [[ "$existing" != "$bundle_id" ]]; then
        echo "error: $dest exists and isn't Tab Editor ($existing); not touching it" >&2
        exit 1
    fi
fi

xcodegen generate --quiet
if ! xcodebuild build \
    -project TabEditor.xcodeproj \
    -scheme TabEditor \
    -configuration Release \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath build/DerivedData >"$log" 2>&1; then
    grep -E "error:" "$log" | grep -vE "DVT|CoreSimulator|CoreDevice" | tail -30 >&2 || true
    echo "Build FAILED. Full log: $log" >&2
    exit 1
fi

mkdir -p "$HOME/Applications"
rm -rf "$dest"
ditto build/DerivedData/Build/Products/Release/TabEditor.app "$dest"
# Tell macOS about the app and the .gp5 type it opens.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "$dest"
echo "Installed $dest"
