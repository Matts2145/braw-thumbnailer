# BRAW Thumbnailer

A free, native macOS Finder Quick Look thumbnail (`QLThumbnailProvider`) and Spacebar preview (`QLPreviewingController`) app for **Blackmagic RAW** (`.braw` / `.braw2`) video files.

- **Finder Thumbnails:** Automatically renders middle-frame video stills in Icon View and Column View.
- **Spacebar Quick Look Preview:** Press Spacebar on any `.braw` file in Finder for a large preview window with **Play / Pause**, interactive frame scrubbing, and resolution/FPS/duration/camera metadata — even without Blackmagic RAW Player or DaVinci Resolve installed.

## Requirements

- **macOS 12.0 Monterey or later** (Universal Binary: **Apple Silicon & Intel**)

## Quick Install / Update (1-Line Command — Recommended)

Open **Terminal** (`Cmd + Space`, type `Terminal`) and paste:

```bash
curl -fsSL https://raw.githubusercontent.com/Matts2145/braw-thumbnailer/main/install.sh | bash
```

This automatically downloads the latest release `.dmg`, installs `BRAWThumbnailer.app` into `/Applications`, clears Gatekeeper quarantine, registers both extensions, refreshes Finder & Quick Look caches, and opens System Settings right to the Quick Look toggles.

1. Enable **both** extensions under Quick Look in the System Settings window that opens:
   - **macOS 15+ / 26+:** **General → Login Items & Extensions → Quick Look (i)** → toggle **On** **BRAW Thumbnailer** AND **BRAW Quick Look Preview**.
   - **macOS 14 Sonoma:** **Privacy & Security → Extensions → Quick Look** → check both.

## Manual DMG Install

1. Download **`BRAWThumbnailer-1.1.1.dmg`** from the [Releases](../../releases) page and open it.
2. Drag **`BRAWThumbnailer.app`** into the **Applications** shortcut inside the disk image.
3. Because this app is **ad-hoc signed** (no paid Apple Developer certificate), macOS Gatekeeper quarantines downloads from the internet (and right-click → Open alone often leaves quarantine on the nested `.appex` extensions). Clear quarantine in Terminal:
   ```bash
   xattr -cr /Applications/BRAWThumbnailer.app
   ```
4. Open **`BRAWThumbnailer.app`** once from `/Applications` to register both extensions.
5. Enable **both** extensions in **System Settings**:
   - **macOS 15+ / 26+:** **System Settings → General → Login Items & Extensions**, scroll to **Extensions**, click **(i)** next to **Quick Look**, and toggle **On** both:
     - **BRAW Thumbnailer** *(Finder thumbnails)*
     - **BRAW Quick Look Preview** *(Spacebar preview)*
   - **macOS 14 Sonoma:** **System Settings → Privacy & Security → Extensions → Quick Look**, and check both **BRAW Thumbnailer** and **BRAW Quick Look Preview**.
6. If Finder still displays generic icons for folders you already viewed, relaunch Finder (`killall Finder` or `Option` + right-click Finder in the Dock → **Relaunch**) or press `Cmd + D` on a clip to test a fresh file.

## Build from Source

Building from source requires:
- **Xcode Command Line Tools** (`xcode-select --install`)
- **Blackmagic RAW Player / SDK** installed in `/Applications/Blackmagic RAW/` (free download from Blackmagic Design)

Clone the repo and run the build script:

```bash
git clone https://github.com/Matts2145/braw-thumbnailer.git
cd braw-thumbnailer
./build_app.sh
```

This compiles Universal (`arm64` + `x86_64`) macOS 12.0+ binaries for `BRAWThumbnailer.app` and both Quick Look extensions, embeds `BlackmagicRawAPI.framework`, ad-hoc signs inside-out with App Sandbox entitlements, installs to `/Applications/BRAWThumbnailer.app`, registers both extensions, and resets Quick Look caches.

To also generate a distributable `.dmg`:

```bash
./build_dmg.sh
```

Remember to enable **BRAW Thumbnailer** and **BRAW Quick Look Preview** under System Settings afterward.

## Checking for Updates

Opening **`BRAWThumbnailer.app`** from `/Applications` automatically checks GitHub Releases for newer versions and offers a **Download Update** button when an update is available. The background Quick Look extensions themselves remain completely offline and never access the network.

## Note on Code Signing

macOS requires App Extensions (`.appex`) to be code-signed and sandboxed. This project uses macOS's built-in ad-hoc signing (`codesign -s -`) with App Sandbox entitlements so anyone can build and run it for free without a paid Apple Developer Program membership.

## License & Trademarks

- The source code in this repository is licensed under the [MIT License](LICENSE).
- No Blackmagic RAW SDK source files or headers are checked into this repository.
- Prebuilt `.dmg` releases bundle `BlackmagicRawAPI.framework` in object code form as permitted under Clause 1.1(d) of the Blackmagic RAW Developer SDK License Agreement.
- *Blackmagic Design* and *Blackmagic RAW* are trademarks of Blackmagic Design Pty. Ltd.
