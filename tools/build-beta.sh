#!/bin/bash
# Builds the locked beta app for testers: exporting needs a Keygen licence key tied to one Mac, and it expires.
#   tools/build-beta.sh      -> ~/Desktop/Genius Palette Pro Beta/Genius Palette Pro.app and a .zip beside it
# Your own builds (Xcode, or xcodebuild without this script) stay unlocked.
set -euo pipefail
cd "$(dirname "$0")/.."
grep -q 'static let account = ""' "Genius Palette Pro/AutoPalette/License.swift" && { echo "Set the Keygen account in Genius Palette Pro/AutoPalette/License.swift first." >&2; exit 1; }
OUT="$HOME/Desktop/Genius Palette Pro Beta"
DD="$(mktemp -d)"
xcodebuild -project "Genius Palette Pro/AutoPalette.xcodeproj" -scheme AutoPalette -configuration Release -derivedDataPath "$DD" \
  OTHER_SWIFT_FLAGS='$(inherited) -D BETA_LOCK' build | tail -3
rm -rf "$OUT"; mkdir -p "$OUT"
cp -R "$DD/Build/Products/Release/Genius Palette Pro.app" "$OUT/"
(cd "$OUT" && ditto -c -k --keepParent "Genius Palette Pro.app" "Genius Palette Pro Beta.zip")
echo "Built: $OUT"
