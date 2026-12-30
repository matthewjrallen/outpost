# Outpost

**One library. Every handheld.**

Outpost is a native macOS ROM library organiser and Android handheld manager. It is designed to make maintaining a central game library and distributing games across multiple handhelds simple, without manually copying files, removing microSD cards or remembering which games are installed on each device.

Keep your ROM collection on your Mac or an external SSD, organise your games into collections, and transfer them to individual handhelds when they are connected. Outpost will remember your library and device inventories even when the hardware is disconnected.

> **Development status:** 0.0.1 development preview. The native app builds on macOS 14 or later for Apple Silicon and Intel. Install Android Platform Tools separately. USB transfers require atomic hard links on the destination. Emulated Android storage and FAT/exFAT cards may reject them. Physical handheld testing is pending.

[Build, install and test locally](docs/DEVELOPMENT.md) · [Release and signing guide](docs/RELEASING.md) · [Changelog](CHANGELOG.md)

## Overview

Outpost is built around three concepts:

- **Sources** — Local folders, external SSDs and other mounted storage containing your master ROM library.
- **Library** — A searchable, locally cached catalogue of games, systems, metadata and custom collections.
- **Devices** — Individual handheld profiles with their own storage locations, installed games and desired collections.

```mermaid
flowchart TD
    A[Mac ROM folder] --> C[Outpost library]
    B[External SSD] --> C
    C --> D[Transfer queue]
    D --> E[Retroid Pocket Nova]
    D --> F[AYN Thor]
    D --> G[Other Android handhelds]
    D --> H[Direct microSD transfer]
```

Your master library remains the source of truth. Outpost copies games by default rather than moving them, so transferring a game to a handheld does not remove the original file.

## Planned features

- Native macOS interface with light and dark appearance.
- Automatic detection of connected Android handhelds.
- USB transfers via Android Debug Bridge (ADB), with wireless support planned.
- Support for local and removable ROM library sources.
- Persistent offline library and device inventories.
- Per-device ROM paths and system folder mappings.
- ES-DE-compatible folder structures and metadata import.
- Search, filters, favourites and custom game collections.
- Transfer queues, progress, cancellation and integrity verification.
- Side-by-side comparison of installed games across handhelds.
- Direct transfer to mounted microSD cards.
- Incremental collection synchronisation with a reviewable change preview.
- Automatic application updates through Sparkle.

## Supported devices

Outpost will initially target the following Android handhelds:

| Device | Planned support |
| --- | --- |
| Retroid Pocket Nova | Primary development and testing target |
| AYN Thor | Primary development and testing target |
| Other Retroid handhelds | Generic Android support; device profiles where validated |
| Other AYN handhelds | Generic Android support; device profiles where validated |
| Anbernic Android handhelds | Planned compatibility |
| AYANEO Android handhelds | Planned compatibility |
| Other Android devices | Generic ADB-based connection |
| Removable microSD cards | Direct macOS filesystem transfers |

Actual compatibility depends on the device's Android version, storage permissions and accessible ROM directories. ADB-based connections require USB debugging and authorisation on the handheld. Support for a particular manufacturer does not imply that every model has been tested.

## Roadmap

The project is divided into five milestones, beginning with reliable file transfers and building towards a complete ROM library organiser.

| Version | Milestone | Status |
| --- | --- | --- |
| 0.0.1 | Foundations and file transfers | In review |
| 0.1.0 | Persistent ROM library | Planned |
| 0.2.0 | Handheld management | Planned |
| 0.3.0 | Smart organisation | Planned |
| 1.0.0 | Synchronisation and polish | Planned |

### 0.0.1 — Foundations and file transfers

Establish a reliable native macOS application that can transfer ROMs to an Android handheld.

- [x] Create the Swift/SwiftUI application and Swift Package Manager project structure.
- [ ] Implement a native window, sidebar, settings and light/dark appearance.
- [ ] Implement ADB discovery, with a guided setup and clear messaging for missing or unauthorised devices.
- [ ] Detect connected devices and retrieve available manufacturer, model and device identifiers.
- [ ] Select a ROM source folder on the Mac or a mounted external SSD.
- [ ] Browse accessible internal and removable storage on connected handhelds.
- [ ] Copy selected files and folders to a user-confirmed destination.
- [ ] Display transfer progress, speed, estimated remaining time and errors.
- [ ] Support cancellation, safe interruption recovery and explicit retry.
- [ ] Check available destination space and handle filename conflicts without silently overwriting files.
- [x] Exclude macOS metadata files such as `.DS_Store` and `._*` from transfers.
- [x] Verify completed transfers at least by file size; never report a partial file as complete.
- [ ] Integrate Sparkle updates, signed update archives and a GitHub Pages appcast.
- [x] Add a repeatable build and release process producing an installable DMG.

**Acceptance criteria:** A user can connect an authorised Nova or Thor, choose ROMs from the Mac or an SSD, transfer them to an accessible ROM folder and see a clear success or failure result. The original files remain unchanged. Cancelling a transfer or disconnecting hardware does not leave a partial file presented as a completed game.

### 0.1.0 — Persistent ROM library

Turn Outpost into an organiser that remains useful when the master ROM drive is disconnected.

- [ ] Support multiple library sources and removable drives.
- [ ] Remember source locations using persistent volume identifiers and relative paths where available, with manual relinking as a fallback.
- [ ] Detect source connection and disconnection automatically.
- [ ] Store the library catalogue in a local SQLite database.
- [ ] Display cached games when a source is offline, clearly distinguishing cached from currently verified information.
- [ ] Recognise gaming systems using ES-DE-compatible directory names and configurable mappings.
- [ ] Search, sort and filter by game, system, source, file type and size.
- [ ] Display game counts and storage totals by system.
- [ ] Group multi-file and multi-disc titles, including supported `.cue`/`.bin` and `.m3u` dependencies.
- [ ] Add incremental library scanning and manual refresh.
- [ ] Persist transfer queues across app restarts and allow transfers to be planned while hardware is offline.
- [ ] Make reconnecting the correct source and destination a prerequisite for running queued transfers; require a user-initiated start or review.

**Acceptance criteria:** Disconnecting a ROM SSD leaves its catalogue available for browsing. Queued transfers survive an app restart. Reconnecting the correct drive restores access without a full library rebuild, and an absent drive is never treated as a deleted library.

### 0.2.0 — Handheld management

Give each handheld an independent identity, storage configuration and game inventory.

- [ ] Create persistent profiles for previously connected Android devices.
- [ ] Recognise devices on reconnect, including devices whose wireless connection addresses change where identity can be verified.
- [ ] Allow custom device names and icons.
- [ ] Provide validated device presets and a generic Android profile.
- [ ] Remember internal storage, microSD storage and ROM root locations per device.
- [ ] Allow per-system folder mappings and configurable ES-DE-compatible layouts.
- [ ] Display available capacity, installed games and last successful inventory scan.
- [ ] Cache device inventories for offline browsing.
- [ ] Compare the master library and individual handhelds in a single view.
- [ ] Add filters for installed, missing and device-only games.
- [ ] Add and remove selected games, with explicit confirmation for removal.
- [ ] Support multiple connected handhelds and explicit destination selection.
- [ ] Support direct transfers to a microSD card mounted on the Mac, with manual device association and validation.

**Acceptance criteria:** The Nova and Thor appear as separate profiles, retain their individual folder mappings and display their last known installed games while disconnected. A transfer cannot accidentally target another handheld merely because it is connected first.

### 0.3.0 — Smart organisation

Make curating and maintaining large game collections easier than managing folders manually.

- [ ] Add favourites and manually curated game collections.
- [ ] Create smart collections based on system, size, region and other available attributes.
- [ ] Assign collections and individual games to a device's desired library.
- [ ] Import existing ES-DE `gamelist.xml` metadata and locally stored artwork.
- [ ] Add list and artwork grid views.
- [ ] Detect exact duplicate ROMs using checksums.
- [ ] Identify potential alternate regions and revisions without treating them as exact duplicates.
- [ ] Filter by region, revision and other parsed or imported metadata.
- [ ] Add bulk renaming and file organisation with dry-run previews, conflict detection and dependency-aware updates.
- [ ] Add optional BIOS file inventory and transfer management, with configurable destination paths and requirements.
- [ ] Estimate additional storage required for selected games and collections.

**Acceptance criteria:** A collection such as *Thor Essentials* can be created from existing DS and 3DS games, assigned to the Thor and prepared for transfer without creating duplicate files in the master library. Renaming and organising games preserves associated files and never silently deletes originals.

### 1.0.0 — Synchronisation and polish

Deliver a complete, reliable workflow for maintaining ROM collections across multiple handhelds.

- [ ] Synchronise selected collections to individual devices.
- [ ] Preview additions, replacements, conflicts and removals before applying changes.
- [ ] Provide add-only synchronisation as the default and opt-in exact-mirror synchronisation for explicitly managed ROM folders.
- [ ] Implement incremental transfers that skip unchanged files.
- [ ] Support SHA-256 integrity verification where the destination transport permits it, with a clearly reported fallback when unavailable.
- [ ] Support paired wireless ADB connections.
- [ ] Support device-to-device transfers via temporary or user-selected Mac storage.
- [ ] Add native transfer completion and failure notifications.
- [ ] Add an optional menu bar companion showing connection and transfer status.
- [ ] Export and import library settings, collections and device profiles.
- [ ] Back up and restore Outpost's library configuration and catalogue.
- [ ] Improve large-library performance, accessibility and keyboard navigation.
- [ ] Complete regression testing, onboarding, documentation and release polish.

**Acceptance criteria:** A user can connect a handheld, review its proposed collection changes and synchronise it with one action. No unreviewed destructive changes are made, unchanged games are skipped, and an interrupted transfer can be safely retried.

## Example workflow

1. Add the ROM folder on your external SSD as a library source.
2. Allow Outpost to catalogue the available systems and games.
3. Connect your Android handheld using USB and authorise ADB access.
4. Select its ROM folder and save the device profile.
5. Choose games or collections to install on the handheld.
6. Review destination paths, required storage and proposed changes.
7. Start the transfer and verify the results.
8. Disconnect the handheld and SSD; continue browsing the cached library and planning your next transfer.

The complete workflow is the target for later milestones; the initial release focuses on steps 1, 3, 5 and 7 for manually selected files.

## ES-DE and other frontends

Outpost is intended to work alongside existing frontends rather than replace them. ES-DE-compatible system folder names will be supported, with custom mappings for other layouts, including devices using Cocoon as their main frontend.

For example, a library might contain:

```text
ROMs/
├── gba/
├── nds/
├── n3ds/
├── gc/
├── ps2/
└── snes/
```

The actual ROM root and supported system directories will be configurable per device. Existing folder layouts should not be rewritten unless the user explicitly requests it. Outpost will not require a particular frontend or emulator to be installed.

## Technical architecture

| Component | Proposed implementation |
| --- | --- |
| Application | Native macOS, Swift and SwiftUI |
| Build system | Swift Package Manager |
| Library database | SQLite |
| Android communication | ADB over USB; wireless ADB later |
| Removable storage detection | Disk Arbitration / NSWorkspace |
| Local file operations | Foundation filesystem APIs |
| Integrity verification | File size checks and SHA-256 where supported |
| Updates | Sparkle 2 |
| Release distribution | GitHub Releases and DMG |
| Update feed | GitHub Pages |

Core functionality should work locally without an account, cloud service or Android companion application. Internet access is needed for downloading updates and any initial dependency setup, not for ordinary local library management.

Outpost requires macOS 14 or later. It detects an existing ADB installation or accepts a manually selected executable. Install Android Platform Tools separately. See the [development guide](docs/DEVELOPMENT.md) for storage requirements and testing.

### Data safety

Outpost must prioritise the integrity of the master library and device storage.

- Copy files by default; never delete source ROMs as a side effect of a transfer.
- Never overwrite or delete existing games without a reviewed, explicit user action.
- Use staged transfers and verify completion before exposing a file as complete, wherever the transport supports it.
- Keep queued operations bound to verified source and device identities, not transient mount paths or connection addresses alone.
- Treat an offline source or device as unavailable, not empty.
- Restrict synchronisation and removal to confirmed, managed ROM directories; reject unsafe paths and traversal outside those directories.
- Exclude saves, save states, emulator configurations and unrelated files from synchronisation and deletion.
- Preserve relative paths and required sidecar files for multi-file titles.
- Never silently continue after a verification failure, storage error or unexpected device disconnection.
- Do not require root access on Android or administrator privileges for routine macOS file transfers.

## Installation and updates

Outpost is available for local testing from source. Run `scripts/test.sh`, `scripts/build-app.sh` and `scripts/package-dmg.sh` in order, then open `dist/Outpost-0.0.1.dmg`. The first public release awaits review.

Once the first release is published, installation is intended to be straightforward:

1. Download the latest DMG from the project's GitHub Releases page.
2. Drag Outpost into the Applications folder.
3. Launch Outpost and complete the initial ADB setup if needed.

Sparkle integration will be included from version `0.0.1`, rather than added retrospectively.

### Release requirements

Every published milestone and patch release should:

- Use a versioned Git tag and GitHub Release with release notes.
- Include an installable DMG and a Sparkle-compatible signed update archive.
- Generate or update the appcast hosted on GitHub Pages.
- Embed the Sparkle public verification key in the application and configure the correct appcast URL.
- Keep the private Sparkle signing key out of the repository, public release assets and build logs; use secure signing credentials.
- Preserve the update signing identity across releases and test upgrades from a previous installed version.
- Keep application version and build identifiers consistent across the bundle, release and appcast.
- Prefer code signing and notarisation when the required Apple Developer credentials are available; Sparkle signing alone does not remove macOS Gatekeeper requirements.

## Testing priorities

- [ ] Nova and Thor USB detection, including unauthorised and disconnected states.
- [ ] Multiple handhelds connected at once and correct destination selection.
- [ ] Internal storage and removable storage access on validated devices.
- [ ] External SSD removal, reconnection and changed mount paths.
- [ ] Offline library browsing and cached device inventory labelling.
- [ ] Transfers involving spaces, Unicode filenames and large files.
- [ ] Insufficient space, duplicate names, cancellation and mid-transfer disconnection.
- [ ] Multi-disc and multi-file games, with missing dependency warnings.
- [ ] Safe exclusion of macOS metadata, saves and unrelated files.
- [ ] Accurate synchronisation previews and no unintended deletions.
- [ ] App restarts, database migrations and queue persistence.
- [ ] Signed Sparkle updates from a previous release.

## Project scope

Outpost is a ROM organiser and device library manager. It is not intended to become:

- An emulator or gaming frontend.
- A ROM or BIOS downloader.
- An emulator installer or Android device setup utility.
- A save-game or save-state synchronisation service.
- A replacement for ES-DE, Cocoon, Syncthing or dedicated scrapers.

Users are responsible for supplying game and BIOS files they are entitled to use. Outpost will not distribute copyrighted game or BIOS content.

## Contributing and licence

The project is intended to be free and open source. A formal licence has not yet been selected; until one is added, no open-source permissions are implied by this README.

Once development begins, bug reports and feature requests can be tracked using GitHub Issues and grouped into the roadmap milestones above. Device compatibility reports should include the handheld model, Android version, connection type and relevant error details, without sharing private device identifiers or copyrighted game files.

## Acknowledgements

Outpost is intended to complement these projects and technologies:

- [Android Debug Bridge](https://developer.android.com/tools/adb) — Android device communication.
- [ES-DE](https://es-de.org/) — Emulation frontend and ROM directory conventions.
- [Sparkle](https://sparkle-project.org/) — Secure macOS application updates.

The application includes the Sparkle 2.10.1 licence in its Resources folder.

---

**Outpost** · One library. Every handheld.
