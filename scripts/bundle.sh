#!/bin/zsh
# Builds AW620M.app from the SwiftPM executable and signs it.
#
# Signing:
#   default                      ad-hoc signature (no keychain access, never blocks). The cdhash
#                                changes on every build, so macOS asks for Input Monitoring again.
#   AW620M_SIGN_IDENTITY=auto    first "Apple Development" identity in the keychain. Keeps the
#                                Input Monitoring grant stable across builds (TCC keys on bundle ID
#                                + certificate). The first run shows a keychain dialog for codesign:
#                                answer "Always Allow" or the script blocks until you do.
#   AW620M_SIGN_IDENTITY=<name>  a specific identity.
#
# The icon comes from App/AppIcon.icns; scripts/make-icon.sh draws it again.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${AW620M_BUILD_CONFIG:-release}"
swift build -c "$CONFIG" --product AW620M
BIN="$(swift build -c "$CONFIG" --show-bin-path)/AW620M"

# AW620M_APP_DIR builds somewhere else, for example while the app in build/ is running.
APP="${AW620M_APP_DIR:-build}/AW620M.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AW620M"
cp App/Info.plist "$APP/Contents/Info.plist"
if [[ -f App/AppIcon.icns ]]; then
  cp App/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
fi

IDENTITY="${AW620M_SIGN_IDENTITY:-}"
if [[ "$IDENTITY" == "auto" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
  [[ -n "$IDENTITY" ]] || { echo "no Apple Development identity found; signing ad-hoc"; }
fi
if [[ -n "$IDENTITY" ]]; then
  echo "signing with: $IDENTITY (a keychain dialog may appear the first time; choose Always Allow)"
  codesign --force --options runtime --timestamp=none --entitlements App/AW620M.entitlements --sign "$IDENTITY" "$APP"
else
  echo "signing ad-hoc (set AW620M_SIGN_IDENTITY=auto for a stable Input Monitoring grant)"
  codesign --force --sign - "$APP"
fi
codesign --verify --verbose=2 "$APP"
echo "built $APP"
