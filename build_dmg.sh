#!/usr/bin/env bash
# build_dmg.sh - Builds BRAWThumbnailer.app and packages it into a distributable .dmg
set -euo pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$DIR"

APP_NAME="BRAWThumbnailer.app"
INSTALL_APP="/Applications/$APP_NAME"
STAGING_DIR="/tmp/BRAWThumbnailer_dmg_staging"
OUT_DMG="$DIR/BRAWThumbnailer-1.0.dmg"

echo "Building and installing $APP_NAME via build_app.sh..."
bash "$DIR/build_app.sh"

echo "Preparing DMG staging directory..."
rm -rf "$STAGING_DIR" "$OUT_DMG"
mkdir -p "$STAGING_DIR"

cp -a "$INSTALL_APP" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

cat << 'EOF' > "$STAGING_DIR/README.txt"
BRAW Thumbnailer 1.0 - Native macOS Finder Thumbnails for .braw Files

Installation:
1. Drag BRAWThumbnailer.app into the Applications shortcut next to it.
2. Open BRAWThumbnailer.app from /Applications once to register the extension.
3. Open System Settings -> General -> Login Items & Extensions -> Quick Look (click i)
   and toggle ON "BRAW Thumbnailer".
4. Relaunch Finder (or duplicate a .braw file) if cached icons remain.

Note for transferring to another Mac:
Because this app is ad-hoc signed without a paid Apple Developer certificate,
macOS Gatekeeper may quarantine it after downloading. If macOS blocks it on
another Mac, run:
  xattr -cr /Applications/BRAWThumbnailer.app
or Right-Click -> Open on BRAWThumbnailer.app first.
EOF

echo "Creating compressed DMG at $OUT_DMG..."
hdiutil create -volname "BRAWThumbnailer" -srcfolder "$STAGING_DIR" -ov -format UDZO "$OUT_DMG"

echo "Cleaning up staging directory..."
rm -rf "$STAGING_DIR"

echo "--------------------------------------------------------"
echo "DMG packaging complete: $OUT_DMG"
echo "--------------------------------------------------------"
