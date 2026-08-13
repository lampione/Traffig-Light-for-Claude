#!/bin/bash
# Builds Traffic Light.app (ad-hoc signed) and installs it to /Applications.
#   ./build.sh           build + install to /Applications
#   ./build.sh --here    build into ./build only, don't install
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Traffic Light"
BUNDLE_ID="com.matteomiceli.trafficlight"
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
SOURCES="Logic.swift Hook.swift HookInstaller.swift TrafficLight.swift main.swift"

echo "==> Cleaning"
rm -rf "$BUILD_DIR"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Generating icon"
swift make-icon.swift "$BUILD_DIR/AppIcon.iconset" >/dev/null
iconutil -c icns "$BUILD_DIR/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Compiling"
# shellcheck disable=SC2086
swiftc -O $SOURCES -o "$APP/Contents/MacOS/TrafficLight"

echo "==> Writing Info.plist"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>               <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>        <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>         <string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key>         <string>TrafficLight</string>
    <key>CFBundleIconFile</key>           <string>AppIcon</string>
    <key>CFBundlePackageType</key>        <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>$VERSION</string>
    <key>CFBundleVersion</key>            <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>     <string>13.0</string>
    <key>LSUIElement</key>                <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Traffic Light focuses the terminal window where a Claude session is running.</string>
</dict>
</plist>
PLIST

echo "==> Code signing (ad-hoc)"
codesign --force --options runtime --entitlements entitlements.plist -s - "$APP" >/dev/null 2>&1 \
    || codesign --force -s - "$APP" >/dev/null 2>&1 || echo "   (signing skipped)"

if [[ "${1:-}" == "--here" ]]; then
    echo "==> Built at: $APP"; exit 0
fi

echo "==> Installing to /Applications"
DEST="/Applications/$APP_NAME.app"
pkill -f "/Applications/$APP_NAME.app" 2>/dev/null || true
sleep 1
rm -rf "$DEST"
cp -R "$APP" "$DEST"

echo "==> Launching"
open "$DEST"
echo "Installed: $DEST"
