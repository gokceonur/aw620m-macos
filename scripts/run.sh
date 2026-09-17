#!/bin/zsh
# Bundle, sign and launch the menu bar app. Pass --demo to run without hardware.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/bundle.sh
pkill -x AW620M 2>/dev/null || true
open -n build/AW620M.app --args "$@"
