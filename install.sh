#!/usr/bin/env bash
# install.sh - One-line installer/updater for BRAW Thumbnailer (macOS 12.0+)
set -euo pipefail

REPO="Matts2145/braw-thumbnailer"
APP_NAME="BRAWThumbnailer.app"
INSTALL_APP="/Applications/$APP_NAME"
OPEN_SETTINGS=1

for arg in "$@"; do
    case "$arg" in
        --no-open-settings)
            OPEN_SETTINGS=0
            ;;
        -h|--help)
            echo "Usage: install.sh [--no-open-settings]"
            exit 0
            ;;
    esac
done

if [ "$(uname -s)" != "Darwin" ]; then
    echo "Error: BRAW Thumbnailer is for macOS only."
    exit 1
fi

OS_VER="$(sw_vers -productVersion)"
OS_MAJOR="${OS_VER%%.*}"
if [ "$OS_MAJOR" -lt 12 ] 2>/dev/null; then
    echo "Warning: macOS $OS_VER detected. BRAW Thumbnailer requires macOS 12.0 (Monterey) or later."
fi

echo "==> Checking latest release on GitHub ($REPO)..."
RELEASE_JSON="$(curl -fsSL \
    -H "Accept: application/vnd.github+json" \
    -H "User-Agent: BRAWThumbnailer-Installer" \
    "https://api.github.com/repos/$REPO/releases/latest")"

PARSED="$(RELEASE_JSON="$RELEASE_JSON" /usr/bin/osascript -l JavaScript -e '
ObjC.import("Foundation");
const env = $.NSProcessInfo.processInfo.environment;
const raw = ObjC.unwrap(env.objectForKey("RELEASE_JSON"));
const data = JSON.parse(raw);
const tag = data.tag_name || "";
let dmgUrl = "";
if (Array.isArray(data.assets)) {
    for (const a of data.assets) {
        if (a && typeof a.name === "string" && a.name.toLowerCase().endsWith(".dmg")) {
            dmgUrl = a.browser_download_url || "";
            break;
        }
    }
}
tag + "\n" + dmgUrl;
')"

TAG_NAME="$(printf '%s\n' "$PARSED" | sed -n '1p')"
DMG_URL="$(printf '%s\n' "$PARSED" | sed -n '2p')"

if [ -z "$TAG_NAME" ] || [ -z "$DMG_URL" ]; then
    echo "Error: Could not find a .dmg release asset on GitHub."
    exit 1
fi

case "$DMG_URL" in
    https://github.com/Matts2145/braw-thumbnailer/releases/download/*)
        ;;
    *)
        echo "Error: Unexpected download URL: $DMG_URL"
        exit 1
        ;;
esac

echo "==> Latest version: $TAG_NAME"

TMP_DIR="$(mktemp -d /tmp/braw-thumbnailer-install.XXXXXX)"
MOUNT_DIR="$TMP_DIR/mnt"
DMG_FILE="$TMP_DIR/BRAWThumbnailer.dmg"
mkdir -p "$MOUNT_DIR"

cleanup() {
    if mount | grep -q " on $MOUNT_DIR "; then
        hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || hdiutil detach "$MOUNT_DIR" -force -quiet 2>/dev/null || true
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "==> Downloading $DMG_URL..."
curl -fL --progress-bar "$DMG_URL" -o "$DMG_FILE"

echo "==> Mounting disk image..."
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT_DIR" "$DMG_FILE" >/dev/null

if [ ! -d "$MOUNT_DIR/$APP_NAME" ]; then
    echo "Error: $APP_NAME not found inside downloaded disk image."
    exit 1
fi

echo "==> Installing $APP_NAME to /Applications..."
pluginkit -r "$INSTALL_APP/Contents/PlugIns/BRAWThumbnailExtension.appex" 2>/dev/null || true
pluginkit -r "$INSTALL_APP/Contents/PlugIns/BRAWPreviewExtension.appex" 2>/dev/null || true

NEED_SUDO=0
if [ ! -w "/Applications" ]; then
    NEED_SUDO=1
elif [ -e "$INSTALL_APP" ] && [ ! -w "$INSTALL_APP" ]; then
    NEED_SUDO=1
fi

if [ "$NEED_SUDO" -eq 1 ]; then
    echo "    (Administrator password required to replace $INSTALL_APP)"
    sudo rm -rf "$INSTALL_APP"
    sudo cp -a "$MOUNT_DIR/$APP_NAME" "$INSTALL_APP"
else
    rm -rf "$INSTALL_APP"
    cp -a "$MOUNT_DIR/$APP_NAME" "$INSTALL_APP"
fi

hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet

echo "==> Clearing quarantine and verifying signature..."
if [ "$NEED_SUDO" -eq 1 ]; then
    sudo xattr -cr "$INSTALL_APP" 2>/dev/null || true
else
    xattr -cr "$INSTALL_APP" 2>/dev/null || true
fi
codesign --verify --deep --strict "$INSTALL_APP"

echo "==> Registering Quick Look extensions with macOS..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_APP"
pluginkit -a "$INSTALL_APP/Contents/PlugIns/BRAWThumbnailExtension.appex"
pluginkit -a "$INSTALL_APP/Contents/PlugIns/BRAWPreviewExtension.appex"
pluginkit -e use -i com.custom.braw.thumbnailer.extension
pluginkit -e use -i com.custom.braw.thumbnailer.preview

echo "==> Refreshing Quick Look cache and Finder..."
qlmanage -r >/dev/null 2>&1 || true
qlmanage -r cache >/dev/null 2>&1 || true
killall com.apple.quicklook.ThumbnailsAgent 2>/dev/null || true
killall Finder 2>/dev/null || true

if [ "$OPEN_SETTINGS" -eq 1 ]; then
    echo "==> Opening System Settings..."
    open "x-apple.systempreferences:com.apple.LoginItems-Settings.extension" 2>/dev/null || true
fi

echo ""
echo "--------------------------------------------------------"
echo "BRAW Thumbnailer ($TAG_NAME) installed!"
echo ""
echo "Final step (one-time macOS toggle):"
echo "  macOS 15+ / 26+:"
echo "    System Settings -> General -> Login Items & Extensions"
echo "    Scroll to Extensions -> click (i) next to Quick Look"
echo "    Toggle ON BOTH:"
echo "      • BRAW Thumbnailer       (Finder icons)"
echo "      • BRAW Quick Look Preview (Spacebar preview)"
echo ""
echo "  macOS 14 Sonoma:"
echo "    System Settings -> Privacy & Security -> Extensions -> Quick Look"
echo "    Check BOTH BRAW Thumbnailer and BRAW Quick Look Preview."
echo "--------------------------------------------------------"
