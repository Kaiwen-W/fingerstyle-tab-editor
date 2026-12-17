#!/usr/bin/env bash
# Full check before every commit: lint, generate the Xcode project, build + test the engine,
# build + test the app. Warnings are errors throughout. Exits non-zero on the first failure.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n==> %s\n' "$1"; }

step "Lint (swift format, strict)"
swift format lint --strict --recursive --parallel Packages App

step "PyGuitarPro reference files up to date"
scripts/pygp references --check

step "Generate Xcode project (xcodegen)"
xcodegen generate --quiet

step "Engine: build + test (swift test)"
swift test --package-path Packages/TabKit

step "Files we write: identical when unchanged; PyGuitarPro and MuseScore read edited ones"
scripts/writer-check.sh

step "App: build + test (xcodebuild)"
scripts/test-app.sh

printf '\nALL CHECKS PASSED\n'
