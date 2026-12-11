#!/bin/bash
# Builds a distributable, notarized DockPreview.dmg.
#   Scripts/release.sh               build, sign, notarize, staple
#   Scripts/release.sh --skip-notarize   build and sign only (Gatekeeper will reject the result)
#
# Needs a "Developer ID Application" certificate and stored notary credentials. Store them once with:
#   xcrun notarytool store-credentials ChargeMenu-notary --apple-id <apple id> --team-id <team id>
# Override the defaults with DEVELOPER_ID (name or SHA-1 hash) and NOTARY_PROFILE.
set -euo pipefail
cd "$(dirname "$0")/.."

# Pinned by SHA-1 hash because two keychains hold a certificate with this name.
DEVELOPER_ID="${DEVELOPER_ID:-097D6277949C6FEFE0012F0AA36F88FBC79F84F1}"
NOTARY_PROFILE="${NOTARY_PROFILE:-ChargeMenu-notary}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
STAGE="build/release"
APP="$STAGE/DockPreview.app"
DMG="build/DockPreview-$VERSION.dmg"

./build.sh

# Re-sign a copy for distribution, so the local development build keeps its own signature.
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R build/DockPreview.app "$APP"
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
codesign --verify --strict --verbose=2 "$APP"

ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "DockPreview" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"

if [[ "${1:-}" == "--skip-notarize" ]]; then
    echo "Built $DMG (signed, NOT notarized)"
    exit 0
fi

xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
echo "Built $DMG (signed, notarized, stapled)"
