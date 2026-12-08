#!/bin/bash
# Archives the Mac app and uploads it to App Store Connect (TestFlight).
# Needs: the app record in App Store Connect (bundle ID com.geniuspalette.app) and Xcode signed in to the paid team.
# Usage: TEAM_ID=9KL5E42B83 ./testflight.sh          (archive + upload)
#        TEAM_ID=9KL5E42B83 ./testflight.sh --archive-only
set -euo pipefail
cd "$(dirname "$0")"
: "${TEAM_ID:?Set TEAM_ID to your Apple Developer Team ID}"
OUT="$PWD/build-testflight"; rm -rf "$OUT"; mkdir -p "$OUT"

xcodebuild -project AutoPalette.xcodeproj -scheme AutoPalette -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$OUT/GPP.xcarchive" \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates archive \
  | grep -E "error:|ARCHIVE (SUCC|FAIL)"
[[ "${1:-}" == "--archive-only" ]] && { echo "Archive: $OUT/GPP.xcarchive"; exit 0; }

cat > "$OUT/ExportOptions.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PL
xcodebuild -exportArchive -archivePath "$OUT/GPP.xcarchive" -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" -allowProvisioningUpdates
