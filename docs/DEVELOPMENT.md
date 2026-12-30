# Development and testing

## Local build

Use macOS 14 or later with Swift 6.2 or later, Xcode 26.3 or recent Command Line Tools, and Python 3. SwiftPM downloads the pinned Sparkle 2.10.1 binary and checks its SHA-256 digest. The only bundled dependency is Sparkle. Its licence is included in the app.

```sh
scripts/test.sh
scripts/build-app.sh
scripts/package-dmg.sh
open dist/Outpost-0.0.1.dmg
```

Drag Outpost to Applications. Use a fresh output directory for subsequent builds, for example `export OUTPOST_OUTPUT_DIR=dist/review-2`. Builds contain arm64 and x86_64 slices. Local ad-hoc signing permits testing on the build Mac. Gatekeeper may block downloaded ad-hoc builds. The [release guide](RELEASING.md) covers signing and distribution.

## USB setup

Install [Android Platform Tools](https://developer.android.com/tools/releases/platform-tools) separately, or run `brew install --cask android-platform-tools`. Outpost checks both Homebrew prefixes and the default Android SDK folder. Use Settings → Devices to select a different executable. Use a trusted ADB installation.

On the handheld, open Settings → About device and tap Build number seven times. Enable USB debugging under Developer options, connect a data-capable USB cable, unlock the device and approve the Mac’s key. Leave the device unlocked during testing. Check the device status in the sidebar. If a connection fails, check the cable, authorisation and ADB path.

Choose a ROM folder with ⌘O. Select a handheld, browse internal storage or a card, and choose **Use This Folder**. In Library, select files and folders with ⌘-click or Shift-click, then choose the device under **Review Transfer**. Check the relative paths, space and conflicts before starting. Outpost includes the system folder names below the source root. For example, selecting `gba/Example.gba` under `ROMs` copies it into `gba` under the chosen destination.

## Architecture

- `Outpost` owns the SwiftUI window, settings, Sparkle controller and session queue. Native controls follow the system appearance. Detached tasks perform discovery, scanning, planning and copying.
- `OutpostCore` separates source enumeration, the ADB process runner, USB discovery, Android storage and reviewed plans. The live source browser provides a boundary for a future SQLite catalogue.
- UserDefaults holds the source path, volume UUID and directory inode, the ADB preference, appearance, update preferences and device-specific destination paths. A missing source remains visible. Relink it if the mount path changes. A source must expose a volume UUID.
- Discovery polls for USB transports. Each command specifies a transport ID and verifies hardware serial, manufacturer and model before storage access. A destination binds the path to its filesystem device and directory inode. Re-select a destination after a change of identity.
- Planning expands selected folders, filters metadata and common saves, settings and artwork, and checks conflicts and capacity. Execution rechecks the manifest, storage and device. Relative paths preserve multi-file layouts. Select all required files together.
- The ADB runner streams binary data through a non-PTY shell. Progress counts bytes written to ADB’s input pipe. Speed is the average since the first file. A successful result requires a remote size check and an explicit verification response. Cancellation interrupts the process. An interruption pauses any remaining queue. Retry opens a fresh review.

## Limitations and manual checks

**Storage must support atomic hard links.** Outpost tests this in a unique hidden directory before streaming, then uses `ln -T` to expose the verified file. Android Toybox `mv -n` checks for an existing file separately from the rename. A competing writer could win that race. Android emulated storage and FAT/exFAT cards may reject hard links. On these volumes Outpost stops with a finalisation error. Verify this on each target before relying on transfers.

The browser recognises `/storage/emulated/0` and standard removable volume IDs. ADB must report a USB transport ID and matching hardware serial. A lost connection can leave a hidden `.outpost-…` staging folder. Inspect it manually. The app only cleans up the current transfer’s staging files. Size verification detects truncation. The review and transfer operate per file, so interruption can leave a partially copied set of games. History and queues last for the session.

Automated tests use temporary directories, mock responses and a local shell fixture. They exercise discovery, offline sources, path validation, conflicts, low space, cancellation, identity checks, short writes, unsupported finalisation and an actual streamed copy. The fixture substitutes macOS equivalents for Android commands.

For manual validation use disposable folders on the Mac and handheld. Test authorisation, two connected devices, both storage types, folder creation, Unicode names, duplicates, cancellation, unplugging and retry. Compare the source and destination bytes independently. Check keyboard navigation, light and dark appearances, settings persistence and the DMG installation. Retroid Pocket Nova and AYN Thor require physical validation.
