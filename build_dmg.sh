#!/usr/bin/env bash
# build_dmg.sh - Builds BRAWThumbnailer.app and packages it into a distributable .dmg
set -euo pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$DIR"

VERSION="1.1.0"
APP_NAME="BRAWThumbnailer.app"
INSTALL_APP="/Applications/$APP_NAME"
STAGING_DIR="/tmp/BRAWThumbnailer_dmg_staging"
OUT_DMG="$DIR/BRAWThumbnailer-${VERSION}.dmg"

echo "Building and installing $APP_NAME via build_app.sh..."
bash "$DIR/build_app.sh"

echo "Preparing DMG staging directory..."
rm -rf "$STAGING_DIR" "$OUT_DMG"
mkdir -p "$STAGING_DIR"

cp -a "$INSTALL_APP" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

cat << 'EOF' > "$STAGING_DIR/README.txt"
BRAW Thumbnailer 1.1.0 - Native Finder Thumbnails & Spacebar Quick Look for .braw

Installation:
1. Drag BRAWThumbnailer.app into the Applications shortcut next to it.
2. Clear Gatekeeper quarantine on the app and nested Quick Look extensions
   (required for downloaded ad-hoc signed apps) by running in Terminal:
     xattr -cr /Applications/BRAWThumbnailer.app
3. Open BRAWThumbnailer.app from /Applications once to register it.
4. Enable BOTH "BRAW Thumbnailer" (Finder icons) and "BRAW Quick Look Preview"
   (Spacebar preview) in System Settings:
   - macOS 15+ / 26+: System Settings -> General -> Login Items & Extensions -> Quick Look (i)
   - macOS 14 Sonoma: System Settings -> Privacy & Security -> Extensions -> Quick Look
5. Relaunch Finder (killall Finder) or duplicate a .braw file if cached icons remain.
EOF

echo "Creating compressed DMG at $OUT_DMG..."
hdiutil create -volname "BRAWThumbnailer" -srcfolder "$STAGING_DIR" -ov -format UDZO "$OUT_DMG"

echo "Cleaning up staging directory..."
rm -rf "$STAGING_DIR"

echo "--------------------------------------------------------"
echo "DMG packaging complete: $OUT_DMG"
echo "--------------------------------------------------------"
