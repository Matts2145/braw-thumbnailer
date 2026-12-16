#!/usr/bin/env bash
# build_app.sh - Compiles, packages, signs, installs, and registers the BRAW QuickLook Thumbnail + Preview Extensions
set -euo pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$DIR"

# SDK Include folder paths to check
SDK_INCLUDES=(
    "/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac/Include"
    "/Applications/Blackmagic RAW SDK/Mac/Include"
)

SDK_PATH=""
for path in "${SDK_INCLUDES[@]}"; do
    if [ -d "$path" ]; then
        SDK_PATH="$path"
        break
    fi
done

if [ -z "$SDK_PATH" ]; then
    echo "Error: Blackmagic RAW SDK Include folder not found!"
    echo "Please make sure the Blackmagic RAW SDK is installed."
    exit 1
fi

echo "Found Blackmagic RAW SDK at: $SDK_PATH"

APP_NAME="BRAWThumbnailer.app"
EXT_NAME="BRAWThumbnailExtension.appex"
PREVIEW_EXT_NAME="BRAWPreviewExtension.appex"
BUILD_DIR="/tmp/BRAWThumbnailer_build"
INSTALL_APP="/Applications/$APP_NAME"
INSTALL_EXT="$INSTALL_APP/Contents/PlugIns/$EXT_NAME"
INSTALL_PREVIEW_EXT="$INSTALL_APP/Contents/PlugIns/$PREVIEW_EXT_NAME"

# Clean previous staging and any stale scratch copy
rm -rf "$BUILD_DIR"
if [ -d "$DIR/$APP_NAME" ]; then
    pluginkit -r "$DIR/$APP_NAME/Contents/PlugIns/$EXT_NAME" 2>/dev/null || true
    pluginkit -r "$DIR/$APP_NAME/Contents/PlugIns/$PREVIEW_EXT_NAME" 2>/dev/null || true
    rm -rf "$DIR/$APP_NAME"
fi

APP_DIR="$BUILD_DIR/$APP_NAME"
EXT_DIR="$APP_DIR/Contents/PlugIns/$EXT_NAME"
PREVIEW_EXT_DIR="$APP_DIR/Contents/PlugIns/$PREVIEW_EXT_NAME"

echo "Creating application bundle directory structure..."
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$EXT_DIR/Contents/MacOS"
mkdir -p "$EXT_DIR/Contents/Frameworks"
mkdir -p "$PREVIEW_EXT_DIR/Contents/MacOS"
mkdir -p "$PREVIEW_EXT_DIR/Contents/Frameworks"

# Write Info.plist for Host Application
cat << 'EOF' > "$APP_DIR/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>BRAWThumbnailer</string>
	<key>CFBundleIdentifier</key>
	<string>com.custom.braw.thumbnailer</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>BRAWThumbnailer</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.1.0</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>MacOSX</string>
	</array>
	<key>CFBundleVersion</key>
	<string>3</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>CFBundleDocumentTypes</key>
	<array>
		<dict>
			<key>CFBundleTypeName</key>
			<string>Blackmagic RAW Video</string>
			<key>CFBundleTypeRole</key>
			<string>Viewer</string>
			<key>LSHandlerRank</key>
			<string>Alternate</string>
			<key>LSItemContentTypes</key>
			<array>
				<string>com.blackmagic-design.braw-movie</string>
				<string>com.blackmagic-design.braw2-movie</string>
				<string>com.blackmagicdesign.braw</string>
			</array>
		</dict>
	</array>
	<key>UTImportedTypeDeclarations</key>
	<array>
		<dict>
			<key>UTTypeIdentifier</key>
			<string>com.blackmagic-design.braw-movie</string>
			<key>UTTypeDescription</key>
			<string>Blackmagic Design Raw Movie</string>
			<key>UTTypeConformsTo</key>
			<array>
				<string>public.movie</string>
				<string>public.data</string>
			</array>
			<key>UTTypeTagSpecification</key>
			<dict>
				<key>public.filename-extension</key>
				<array>
					<string>braw</string>
				</array>
				<key>public.mime-type</key>
				<array>
					<string>movie/x-braw</string>
				</array>
			</dict>
		</dict>
		<dict>
			<key>UTTypeIdentifier</key>
			<string>com.blackmagic-design.braw2-movie</string>
			<key>UTTypeDescription</key>
			<string>Blackmagic Design Raw Movie</string>
			<key>UTTypeConformsTo</key>
			<array>
				<string>public.movie</string>
				<string>public.data</string>
			</array>
			<key>UTTypeTagSpecification</key>
			<dict>
				<key>public.filename-extension</key>
				<array>
					<string>braw2</string>
				</array>
				<key>public.mime-type</key>
				<array>
					<string>movie/x-braw</string>
				</array>
			</dict>
		</dict>
	</array>
</dict>
</plist>
EOF

# Write Info.plist for Thumbnail Extension
cat << 'EOF' > "$EXT_DIR/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleDisplayName</key>
	<string>BRAW Thumbnailer</string>
	<key>CFBundleExecutable</key>
	<string>BRAWThumbnailExtension</string>
	<key>CFBundleIdentifier</key>
	<string>com.custom.braw.thumbnailer.extension</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>BRAWThumbnailExtension</string>
	<key>CFBundlePackageType</key>
	<string>XPC!</string>
	<key>CFBundleShortVersionString</key>
	<string>1.1.0</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>MacOSX</string>
	</array>
	<key>CFBundleVersion</key>
	<string>3</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSExtension</key>
	<dict>
		<key>NSExtensionAttributes</key>
		<dict>
			<key>QLSupportedContentTypes</key>
			<array>
				<string>com.blackmagic-design.braw-movie</string>
				<string>com.blackmagic-design.braw2-movie</string>
				<string>com.blackmagicdesign.braw</string>
			</array>
			<key>QLThumbnailMinimumDimension</key>
			<integer>0</integer>
		</dict>
		<key>NSExtensionPointIdentifier</key>
		<string>com.apple.quicklook.thumbnail</string>
		<key>NSExtensionPrincipalClass</key>
		<string>BRAWThumbnailProvider</string>
	</dict>
</dict>
</plist>
EOF

# Write Info.plist for Spacebar Quick Look Preview Extension
cat << 'EOF' > "$PREVIEW_EXT_DIR/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleDisplayName</key>
	<string>BRAW Quick Look Preview</string>
	<key>CFBundleExecutable</key>
	<string>BRAWPreviewExtension</string>
	<key>CFBundleIdentifier</key>
	<string>com.custom.braw.thumbnailer.preview</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>BRAWPreviewExtension</string>
	<key>CFBundlePackageType</key>
	<string>XPC!</string>
	<key>CFBundleShortVersionString</key>
	<string>1.1.0</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>MacOSX</string>
	</array>
	<key>CFBundleVersion</key>
	<string>3</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSExtension</key>
	<dict>
		<key>NSExtensionAttributes</key>
		<dict>
			<key>QLSupportedContentTypes</key>
			<array>
				<string>com.blackmagic-design.braw-movie</string>
				<string>com.blackmagic-design.braw2-movie</string>
				<string>com.blackmagicdesign.braw</string>
			</array>
			<key>QLSupportsSearchableItems</key>
			<false/>
		</dict>
		<key>NSExtensionPointIdentifier</key>
		<string>com.apple.quicklook.preview</string>
		<key>NSExtensionPrincipalClass</key>
		<string>BRAWPreviewViewController</string>
	</dict>
</dict>
</plist>
EOF

echo "Compiling Host Application wrapper (Universal arm64 + x86_64, macOS 14.0+)..."
clang -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -fobjc-arc -framework Cocoa \
  -o "$APP_DIR/Contents/MacOS/BRAWThumbnailer" main.m

echo "Compiling BlackmagicRawAPIDispatch.cpp (Universal arm64 + x86_64, macOS 14.0+)..."
clang++ -std=c++11 -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -fapplication-extension -I"$SDK_PATH" \
  -c "$SDK_PATH/BlackmagicRawAPIDispatch.cpp" \
  -o "$BUILD_DIR/BlackmagicRawAPIDispatch.o"

echo "Compiling QuickLook Thumbnail Extension (Universal arm64 + x86_64, macOS 14.0+)..."
clang++ -std=c++11 -ObjC++ -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -fobjc-arc -fapplication-extension -e _NSExtensionMain \
  -I"$SDK_PATH" \
  BRAWThumbnailProvider.mm \
  "$BUILD_DIR/BlackmagicRawAPIDispatch.o" \
  -framework CoreServices \
  -framework ImageIO \
  -framework CoreGraphics \
  -framework Foundation \
  -framework Cocoa \
  -framework AppKit \
  -framework QuickLookThumbnailing \
  -o "$EXT_DIR/Contents/MacOS/BRAWThumbnailExtension"

echo "Compiling QuickLook Preview Extension (Universal arm64 + x86_64, macOS 14.0+)..."
clang++ -std=c++11 -ObjC++ -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -fobjc-arc -fapplication-extension -e _NSExtensionMain \
  -I"$SDK_PATH" \
  BRAWPreviewViewController.mm \
  "$BUILD_DIR/BlackmagicRawAPIDispatch.o" \
  -framework CoreServices \
  -framework ImageIO \
  -framework CoreGraphics \
  -framework QuartzCore \
  -framework Foundation \
  -framework Cocoa \
  -framework AppKit \
  -framework QuickLookUI \
  -o "$PREVIEW_EXT_DIR/Contents/MacOS/BRAWPreviewExtension"

# Bundle BlackmagicRawAPI.framework (prefer Blackmagic RAW Player 6.1)
FRAMEWORK_SRC=""
FRAMEWORK_PATHS=(
    "/Applications/Blackmagic RAW/Blackmagic RAW Player.app/Contents/Frameworks/BlackmagicRawAPI.framework"
    "/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac/Libraries/BlackmagicRawAPI.framework"
    "/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Frameworks/BlackmagicRawAPI.framework"
)
for p in "${FRAMEWORK_PATHS[@]}"; do
    if [ -d "$p" ]; then
        FRAMEWORK_SRC="$p"
        break
    fi
done

if [ -n "$FRAMEWORK_SRC" ]; then
    echo "Bundling BlackmagicRawAPI.framework from: $FRAMEWORK_SRC"
    cp -a "$FRAMEWORK_SRC" "$EXT_DIR/Contents/Frameworks/"
    cp -a "$FRAMEWORK_SRC" "$PREVIEW_EXT_DIR/Contents/Frameworks/"
else
    echo "Error: BlackmagicRawAPI.framework not found in standard search paths!"
    exit 1
fi

echo "Installing to /Applications/$APP_NAME..."
pluginkit -r "$INSTALL_EXT" 2>/dev/null || true
pluginkit -r "$INSTALL_PREVIEW_EXT" 2>/dev/null || true
rm -rf "$INSTALL_APP"
cp -a "$APP_DIR" "$INSTALL_APP"
rm -rf "$BUILD_DIR"

sign_extension_inside_out() {
    local appex_path="$1"
    local libs_dir="$appex_path/Contents/Frameworks/BlackmagicRawAPI.framework/Versions/A/Libraries"
    if [ -d "$libs_dir" ]; then
        for f in "$libs_dir"/*; do
            if [ -f "$f" ] && [ ! -L "$f" ]; then
                codesign -s - --force "$f"
            fi
        done
    fi
    codesign -s - --force "$appex_path/Contents/Frameworks/BlackmagicRawAPI.framework"
    codesign -s - --entitlements "$DIR/entitlements.plist" --force "$appex_path"
}

echo "Code-signing installed bundle strictly inside-out (ad-hoc with sandbox)..."
sign_extension_inside_out "$INSTALL_EXT"
sign_extension_inside_out "$INSTALL_PREVIEW_EXT"
codesign -s - --entitlements "$DIR/app_entitlements.plist" --force "$INSTALL_APP"

echo "Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$INSTALL_APP"

echo "Registering application and QuickLook Extensions with macOS..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_APP"
pluginkit -a "$INSTALL_EXT"
pluginkit -a "$INSTALL_PREVIEW_EXT"
pluginkit -e use -i com.custom.braw.thumbnailer.extension
pluginkit -e use -i com.custom.braw.thumbnailer.preview

echo "Refreshing QuickLook cache, ThumbnailsAgent, and Finder..."
qlmanage -r
qlmanage -r cache
killall com.apple.quicklook.ThumbnailsAgent 2>/dev/null || true
killall Finder 2>/dev/null || true

echo "--------------------------------------------------------"
echo "Installation complete!"
echo "$INSTALL_APP has been built, signed, and registered."
echo "--------------------------------------------------------"
