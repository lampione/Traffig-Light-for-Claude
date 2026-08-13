#!/bin/bash
# Builds a styled DMG: app icon on the left, an Applications shortcut on the
# right, and a background that says "drag here".
#   ./make-dmg.sh "<path/to/Traffic Light.app>" "<out.dmg>"
set -euo pipefail
cd "$(dirname "$0")"

APP="${1:?path to .app}"
OUT="${2:?output dmg path}"
NAME="Traffic Light"

STAGE="$(mktemp -d)"
MOUNT="$(mktemp -d)"
RW="$(mktemp -u).dmg"
trap 'hdiutil detach "$MOUNT" >/dev/null 2>&1 || true; rm -rf "$STAGE" "$MOUNT" "$RW"' EXIT

echo "==> Staging"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
mkdir "$STAGE/.background"
swift make-dmg-bg.swift "$STAGE/.background/bg.png" >/dev/null

echo "==> Creating read-write image"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
hdiutil attach "$RW" -mountpoint "$MOUNT" -nobrowse >/dev/null

echo "==> Applying window layout (Finder)"
osascript <<OSA 2>/dev/null || echo "   (layout step skipped — DMG still has the Applications shortcut)"
tell application "Finder"
    tell disk "$NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 800, 520}
        set theView to the icon view options of container window
        set arrangement of theView to not arranged
        set icon size of theView to 96
        set background picture of theView to file ".background:bg.png"
        set position of item "$NAME.app" of container window to {150, 210}
        set position of item "Applications" of container window to {450, 210}
        update without registering applications
        delay 1
        close
    end tell
end tell
OSA

sync
hdiutil detach "$MOUNT" >/dev/null
trap 'rm -rf "$STAGE" "$MOUNT" "$RW"' EXIT

echo "==> Compressing"
rm -f "$OUT"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT" >/dev/null
echo "==> Built $OUT"
