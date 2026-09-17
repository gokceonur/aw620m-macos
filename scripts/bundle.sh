#!/bin/zsh
# Builds AW620M.app from the SwiftPM executable and signs it.
# AW620M_SIGN_IDENTITY: an "Apple Development: …" identity keeps the Input Monitoring grant
# stable across builds (TCC keys on bundle ID + certificate). Unset → ad-hoc signature, which
# changes the cdhash on every build and makes macOS ask again.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${AW620M_BUILD_CONFIG:-release}"
swift build -c "$CONFIG" --product AW620M
BIN="$(swift build -c "$CONFIG" --show-bin-path)/AW620M"

APP="build/AW620M.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AW620M"
cp App/Info.plist "$APP/Contents/Info.plist"
if [[ -f App/AppIcon.icns ]]; then
  cp App/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
fi

IDENTITY="${AW620M_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
fi
if [[ -n "$IDENTITY" ]]; then
  echo "signing with: $IDENTITY"
  codesign --force --options runtime --timestamp=none --entitlements App/AW620M.entitlements --sign "$IDENTITY" "$APP"
else
  echo "signing ad-hoc (set AW620M_SIGN_IDENTITY for a stable TCC entry)"
  codesign --force --sign - "$APP"
fi
codesign --verify --verbose=2 "$APP"
echo "built $APP"
