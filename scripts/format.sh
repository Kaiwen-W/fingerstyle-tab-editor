#!/usr/bin/env bash
# Rewrite Swift files in place to match .swift-format (fixes most lint failures).
set -euo pipefail
cd "$(dirname "$0")/.."

swift format format --in-place --recursive --parallel Packages App
