# BRAW Thumbnailer

A free, native macOS Finder Quick Look thumbnail extension (`QLThumbnailProvider`) for **Blackmagic RAW** (`.braw` / `.braw2`) video files. It decodes the middle frame of each clip on the CPU so `.braw` files show frame stills in Finder Icon View, Column View, and Quick Look previews without paid subscriptions.

## Requirements

- **Apple Silicon Mac (`arm64`)**
- **macOS 12.0 Monterey or later** (tested on macOS 26.5)

## Install from Release (Recommended)

1. Download **`BRAWThumbnailer-1.0.dmg`** from the [Releases](../../releases) page and open it.
2. Drag **`BRAWThumbnailer.app`** into the **Applications** shortcut inside the disk image.
3. Because this app is **ad-hoc signed** (no paid Apple Developer certificate), macOS Gatekeeper will quarantine downloads from the internet. Clear quarantine before first launch by either:
   - Right-clicking `/Applications/BRAWThumbnailer.app` and choosing **Open**, **or**
   - Running in Terminal:
     ```bash
     xattr -cr /Applications/BRAWThumbnailer.app
     ```
4. Open **`BRAWThumbnailer.app`** once from `/Applications` and click **Open Extension Settings**.
5. In **System Settings → General → Login Items & Extensions**, scroll to **Extensions**, click **(i)** next to **Quick Look**, and toggle **BRAW Thumbnailer** **On**.
6. If Finder still displays generic icons for folders you already viewed, relaunch Finder (`Option` + right-click Finder in the Dock → **Relaunch**) or press `Cmd + D` on a clip to test a fresh file.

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

This compiles `BRAWThumbnailer.app`, embeds `BlackmagicRawAPI.framework`, ad-hoc signs inside-out with App Sandbox entitlements, installs to `/Applications/BRAWThumbnailer.app`, registers the extension, and resets Quick Look caches.

To also generate a distributable `.dmg`:

```bash
./build_dmg.sh
```

Remember to enable **BRAW Thumbnailer** under **System Settings → General → Login Items & Extensions → Quick Look (i)** afterward.

## Note on Code Signing

macOS requires App Extensions (`.appex`) to be code-signed and sandboxed. This project uses macOS's built-in ad-hoc signing (`codesign -s -`) with `com.apple.security.app-sandbox` and `com.apple.security.files.user-selected.read-only` entitlements so anyone can build and run it for free without a paid Apple Developer Program membership.

## License & Trademarks

- The source code in this repository is licensed under the [MIT License](LICENSE).
- No Blackmagic RAW SDK source files or headers are checked into this repository.
- Prebuilt `.dmg` releases bundle `BlackmagicRawAPI.framework` in object code form as permitted under Clause 1.1(d) of the Blackmagic RAW Developer SDK License Agreement.
- *Blackmagic Design* and *Blackmagic RAW* are trademarks of Blackmagic Design Pty. Ltd.
