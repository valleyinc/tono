#!/bin/zsh
# Release build: Developer ID signature + hardened runtime + Apple notarization → build/Tono-<version>.zip
# and its .sha256 (upload both to the GitHub release; install.sh verifies the checksum).
#
# One-time setup (needs a paid Apple Developer account):
#   1. Install a "Developer ID Application" certificate in the login keychain.
#   2. xcrun notarytool store-credentials tono-notary --apple-id <email> --team-id <TEAMID>
#      (asks for an app-specific password from appleid.apple.com)
#
# Usage: scripts/release.sh            # identity found automatically
#        IDENTITY="Developer ID Application: Valley Inc. (TEAMID)" scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-tono-notary}"
IDENTITY="${IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)}"
[[ -n "$IDENTITY" ]] || { echo "No Developer ID Application certificate found." >&2; exit 1; }

./build.sh
APP="build/Tono.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
ZIP="build/Tono-$VERSION.zip"

codesign --force --deep --options runtime --timestamp \
  --entitlements Resources/Tono.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
rm "$ZIP" && ditto -c -k --keepParent "$APP" "$ZIP" # zip again so it carries the stapled ticket
spctl --assess --type execute --verbose "$APP"
(cd build && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256") # read by install.sh
echo "OK: $ZIP (+ .sha256)"
