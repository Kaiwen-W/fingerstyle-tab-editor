#!/usr/bin/env bash
# One-time setup on a fresh clone: checks the required tools and generates the Xcode project.
set -euo pipefail
cd "$(dirname "$0")/.."

need() {
    command -v "$1" >/dev/null || {
        echo "missing: $1 ($2)" >&2
        exit 1
    }
}
need xcodebuild "install Xcode"
need swift "install Xcode"
need xcodegen "brew install xcodegen"
swift format --version >/dev/null

xcodegen generate --quiet
echo "bootstrap OK"
