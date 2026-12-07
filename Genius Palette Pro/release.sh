#!/bin/bash
# Builds, signs (Developer ID), notarises and packages Genius Palette Pro as a .dmg.
#
# One-time setup:
#   1. Create a "Developer ID Application" certificate in Xcode (Settings > Accounts > Manage Certificates).
#   2. Create an app-specific password at appleid.apple.com, then store it in the keychain:
#        xcrun notarytool store-credentials GPP-Notary --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
#      (it prompts for the password, so it never goes in a file or chat)
#
# Usage:  TEAM_ID=ABCDE12345 ./release.sh
#         ./release.sh --check     (build with hardened runtime, ad-hoc signed, no notarisation)
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Genius Palette Pro"
PROFILE="${NOTARY_PROFILE:-GPP-Notary}"
OUT="$PWD/build-release"
DERIVED="$OUT/derived"

if [[ "${1:-}" == "--check" ]]; then
  xcodebuild -project AutoPalette.xcodeproj -scheme AutoPalette -configuration Release \
    -derivedDataPath "$DERIVED" ENABLE_HARDENED_RUNTIME=YES build | grep -E "error:|BUILD (SUCC|FAIL)"
  codesign -dvv "$DERIVED/Build/Products/Release/$APP_NAME.app" 2>&1 | grep -E "flags|Identifier"
  exit 0
fi

: "${TEAM_ID:?Set TEAM_ID to your Apple Developer Team ID}"
IDENTITY=$(security find-identity -v -p codesigning | grep "Developer ID Application" | grep "($TEAM_ID)" | head -1 | sed -E 's/.*"(.*)"/\1/')
[[ -n "$IDENTITY" ]] || { echo "No Developer ID Application certificate found for team $TEAM_ID"; exit 1; }
echo "Signing as: $IDENTITY"

rm -rf "$OUT"; mkdir -p "$OUT"
xcodebuild -project AutoPalette.xcodeproj -scheme AutoPalette -configuration Release \
  -derivedDataPath "$DERIVED" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM="$TEAM_ID" \
  ENABLE_HARDENED_RUNTIME=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS="--timestamp" build \
  | grep -E "error:|BUILD (SUCC|FAIL)"

APP="$DERIVED/Build/Products/Release/$APP_NAME.app"
codesign --verify --deep --strict --verbose=2 "$APP"

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$APP/Contents/Info.plist")
DMG="$OUT/Genius-Palette-Pro-$VERSION-$BUILD.dmg"

echo "Notarising app..."
ditto -c -k --keepParent "$APP" "$OUT/app.zip"
xcrun notarytool submit "$OUT/app.zip" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"

echo "Building dmg..."
STAGE="$OUT/stage"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"; ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
codesign --sign "$IDENTITY" --timestamp "$DMG"

echo "Notarising dmg..."
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "Done: $DMG"
