#!/usr/bin/env bash
# One-time setup on a fresh clone: checks the required tools, generates the Xcode project and
# creates the Python test-tooling environment (tools/pygp/.venv; installing needs the network once).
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
need python3 "install Xcode command line tools"
swift format --version >/dev/null

xcodegen generate --quiet
if [[ ! -x tools/pygp/.venv/bin/python ]]; then
    python3 -m venv tools/pygp/.venv
fi
tools/pygp/.venv/bin/pip install --disable-pip-version-check -q -r tools/pygp/requirements.txt
if [[ ! -d SoundBanks/Martin-HD28 || ! -d SoundBanks/My-guitar-hits ]]; then
    echo "note: SoundBanks/ isn't here (it isn't in git), so the app will build but not play"
fi
echo "bootstrap OK"
