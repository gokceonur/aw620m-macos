#!/bin/zsh
# Draws App/AppIcon.icns from the artwork in the app. Run it after a change to MouseArtwork.swift or
# AppIcon.swift; the result is checked in, so a normal build does not need it.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swift run AW620M --demo --render-icon "$WORK/icon.png"
SET="$WORK/AppIcon.iconset"
mkdir "$SET"
for size in 16 32 128 256 512; do
  sips -z $size $size "$WORK/icon.png" --out "$SET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$WORK/icon.png" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o App/AppIcon.icns
echo "wrote App/AppIcon.icns"
