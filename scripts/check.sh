#!/bin/zsh
# Everything that must pass before a commit: style, build, tests. Needs no mouse.
# `scripts/check.sh --fix` corrects the style first.
set -euo pipefail
cd "$(dirname "$0")/.."
FILES=(Sources Tests Package.swift)
[[ "${1:-}" == "--fix" ]] && xcrun swift-format format --in-place --recursive $FILES
xcrun swift-format lint --strict --recursive $FILES
echo "style: ok"
swift build
swift test
