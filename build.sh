#!/bin/bash
# Builds DockPreview.app (native arm64), signs it, and optionally installs it.
#   ./build.sh            build into ./build/DockPreview.app
#   ./build.sh --install  also copy to /Applications and (re)launch
set -euo pipefail
cd "$(dirname "$0")"

# Signing identity, by SHA-1 hash: several certificates share the name "Apple Development",
# and the app must keep being signed with the same one or macOS forgets its permissions.
# List the available ones with: security find-identity -v -p codesigning
IDENTITY="${CODESIGN_IDENTITY:-103423F9C60345503B2F55D8F49D1115A395CB8E}"
APP="build/DockPreview.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/DockPreview"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DockPreview"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable signing identity keeps the Accessibility / Screen Recording grants across rebuilds.
codesign --force --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x DockPreview 2>/dev/null || true
    rm -rf /Applications/DockPreview.app
    cp -R "$APP" /Applications/DockPreview.app
    touch /Applications/DockPreview.app   # makes Finder pick up a changed icon
    open /Applications/DockPreview.app
    echo "Installed and launched /Applications/DockPreview.app"
fi
