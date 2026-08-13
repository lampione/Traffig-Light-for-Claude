#!/bin/bash
# Builds a Developer ID-signed, notarized, stapled Traffic Light.app inside a DMG.
#
# One-time setup (needs your paid Apple Developer account):
#   1. In Xcode or developer.apple.com, create a "Developer ID Application"
#      certificate and install it in your login keychain.
#   2. Store notarization credentials once:
#        xcrun notarytool store-credentials trafficlight-notary \
#          --apple-id "you@example.com" \
#          --team-id "YOURTEAMID" \
#          --password "app-specific-password"   # from appleid.apple.com
#
# Then run:
#   DEV_ID="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE="trafficlight-notary" ./release.sh
set -euo pipefail
cd "$(dirname "$0")"

: "${DEV_ID:?Set DEV_ID to your 'Developer ID Application: …' identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your stored notarytool profile name}"

APP_NAME="Traffic Light"
VERSION="$(tr -d '[:space:]' < VERSION)"
DIST="dist"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/TrafficLight-$VERSION.dmg"

echo "==> Building unsigned bundle"
./build.sh --here
rm -rf "$DIST"; mkdir -p "$DIST"
cp -R "build/$APP_NAME.app" "$APP"

echo "==> Signing with Developer ID + Hardened Runtime"
codesign --force --deep --options runtime --timestamp \
    --entitlements entitlements.plist \
    -s "$DEV_ID" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "==> Notarizing the app, then stapling it"
ZIP="$DIST/app.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"   # so it's verified even offline
rm -f "$ZIP"

echo "==> Building styled DMG"
./make-dmg.sh "$APP" "$DMG"

echo "==> Notarizing the DMG, then stapling it"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"

echo "==> Done: $DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG" || true

if git rev-parse --git-dir >/dev/null 2>&1; then
    echo "Tip: tag this release -> git tag v$VERSION && git push origin v$VERSION"
fi
