#!/usr/bin/env bash
# Bundle the SwiftPM executable into a signed JoyBar.app (a menu-bar agent).
# The SwiftPM package stays the source of truth for logic + tests; this just
# wraps the release binary in a real, code-signed .app.
set -euo pipefail
cd "$(dirname "$0")"

APP="JoyBar.app"
# Signing identity. Defaults to ad-hoc ("-") so the build works out of the box.
# Set JOYBAR_SIGN_IDENTITY to a real Developer identity (e.g. "Apple Development:
# Your Name (TEAMID)") for a durable code identity — that stops Keychain items
# re-prompting and unlocks notifications / launch-at-login.
IDENTITY="${JOYBAR_SIGN_IDENTITY:--}"

echo "→ building release binary"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/JoyBar"

[ -f Resources/AppIcon.icns ] || { echo "→ generating icon"; swift scripts/make-icon.swift Resources/AppIcon.icns; }

echo "→ assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/JoyBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "→ signing with: $IDENTITY"
codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$APP"
codesign --verify --verbose "$APP"

echo "✓ built $APP — double-click it, or drag to /Applications."
echo "  A Finder-launched app has no shell env, so configure it once with e.g.:"
echo "    defaults write tv.joystick.joybar JOYBAR_BASE_URL   https://joystick.tv"
echo "    defaults write tv.joystick.joybar JOYBAR_CLIENT_ID  <your client id>"
echo "  (Public client — no secret needed.)"
