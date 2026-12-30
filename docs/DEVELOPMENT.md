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

Install [Android Platform Tools](https://developer.android.com/tools/releases/platform-tools) separately, or run `brew install --cask android-platform-tools`. Outpost checks ANDROID_HOME and ANDROID_SDK_ROOT, both Homebrew prefixes and the default Android SDK folder. Use Settings → Devices to select a different executable. Use a trusted ADB installation.

On the handheld, open Settings → About device and tap Build number seven times. Enable USB debugging under Developer options, connect a data-capable USB cable, unlock the device and approve the Mac’s key. Leave the device unlocked during testing. Check the device status in Destination. If a connection fails, check the cable, authorisation and ADB path.

Press ⌘O or drop one ROM into the window. Choose the handheld by name and USB transport number. Browse and select **Use This Folder** or enter an existing absolute directory under `/storage/emulated/0` or `/storage/XXXX-XXXX`. Select **Transfer ROM**, review the device and path, then confirm. Expand **Transfer Details** and use **Copy Diagnostics** to share a sanitised report.

## Architecture and limitations

- SwiftUI owns the single-file selection, device picker, settings and Sparkle controller. UserDefaults retains the ADB preference, appearance, update settings and per-device destinations. Folder selections and successful manual paths are remembered.
- OutpostCore runs the installed ADB executable directly off the main actor. It polls `devices -l`, reads device properties, rechecks the selected connection and uses `-t` to address that exact transport. The transport number can change after reconnection.
- Before `push`, Outpost checks the regular file, folder identity, permissions, conflict and free space. It uses a unique hidden staging directory, checks the source again, and compares the remote byte count before and after publication. Progress is indeterminate because a piped ADB process may emit no intermediate counts. Size checks cannot detect same-length corruption.
- Before upload, review the device, folder and filename. For an existing regular file the dialog shows both byte counts and defaults to **Cancel**. Only **Replace** permits replacement for this attempt. Outpost rejects directories and symlinks.
- Outpost rechecks absence or the existing file’s device, inode, size, modification and change times before upload and immediately before rename. A detected change stops the copy. It uses Android `mv -nT` for a new file and `mv -fT` for an approved replacement. A skipped rename can return success, so the temporary name must disappear and the final file must match the expected size.
- These checks cannot exclude an external writer racing the final rename or a change that preserves the observed metadata. Avoid concurrent writes to the same path. A completed replacement cannot be undone by Outpost.
- Cancellation interrupts ADB. Cleanup checks the staging directory identity and only targets this attempt’s temporary path. Disconnects may leave a hidden `.outpost-…` folder. If interrupted after publication, check the final path before retrying. Outpost never removes that path.
- This preview handles standalone files. It does not collect companion files, scan folders or resume interrupted transfers.

## Validation

Automated tests use temporary folders and a mock ADB executable. The shell fixture substitutes macOS commands for Android utilities and exercises approval and cancellation of replacements, changed destinations, competing writers, failed and truncated pushes, cancellation and both size checks.

Use disposable paths on the Retroid Pocket Nova and AYN Thor. Check USB debugging, authorisation, multiple devices, internal and removable storage, manual entry, Unicode, low space, conflicts, cancellation, cable removal and SSD removal. Compare bytes independently. Verify keyboard navigation, drag and drop, appearance, destination persistence, diagnostics, DMG installation and Sparkle settings. Successful physical transfers remain unverified.


### Retroid Pocket Nova storage check

On the connected Android 13 Nova, a disposable 28,984,816-byte file reached staging and passed size verification. Internal shared storage and the inserted card both returned “Function not implemented” for hard links. A separate diagnostic using Linux `renameat2(RENAME_NOREPLACE)` returned EINVAL on both shared volumes and succeeded in the shell’s private test folder. That helper is excluded from the app. These checks were performed on an earlier build. The current workflow removes the hard-link requirement and awaits physical testing.
