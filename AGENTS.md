# Outpost — Agent instructions

Outpost is a native macOS ROM library organiser and Android handheld manager. README is the approved five-milestone roadmap; do not imply planned features are implemented. Start with the requested milestone only. Use Swift 6, SwiftUI and Swift Package Manager for macOS 14 or later on Apple Silicon and Intel. Keep SQLite cataloguing within its planned milestone. Use the user-installed ADB executable and the pinned Sparkle dependency.

## Agent workflow

- Read this file, applicable nested instructions, README, roadmap and relevant architecture/build/release documentation before editing. Inspect the implementation rather than guessing paths or APIs.
- Keep changes scoped to the requested issue or milestone. Preserve user edits; never silently stash, reset, discard or overwrite unrelated work.
- Start from the latest origin/main in a separate task branch or worktree. Reuse existing task branches where appropriate. Use `release/<version>` for planned version updates, `hotfix/<version>` for hotfix releases, and `feature/<name>`, `fix/<name>` or `docs/<name>` otherwise. Avoid overlapping worktrees and coordinate concurrent agents.
- Review the diff, run relevant checks, update documentation and changelog as appropriate, and commit only task-related changes. Push the branch and open a PR to main with a summary, tests, limitations and relevant issue links. Leave it open for Matthew to review and merge unless explicitly instructed otherwise. Never push directly to main, bypass protection, force-push or rewrite published history. If blocked, report the blocker.
- Keep native macOS UI conventions, keyboard navigation, accessibility, responsive layout and light/dark appearance. Prefer existing services, Apple frameworks and pinned dependencies; avoid unrelated rewrites or new dependencies. Preserve settings, data and bundle identity. Do not add telemetry, mandatory accounts or change licensing without approval.
- Use isolated fixtures and temporary directories for tests. Do not report unperformed checks as passed. Report the branch, PR URL, tests actually run and remaining manual checks.

## Release gate

- Documentation-only and non-versioned work must not bump versions, tag builds or publish releases. For requested version updates, inspect existing versions, milestones and tags; keep marketing version, increasing build number, tag, assets and update metadata consistent.
- Before merge, build/test and stage local artifacts only. Publish only from the reviewed release commit on main after the PR is merged and validation succeeds, following the project-specific release policy below. Older instructions to commit directly to main are superseded by this PR-first gate. Report any conflicting release automation; do not bypass the gate.
- Preserve published tags/assets, bundle ID, signing identity, public key and feed URL. Never expose private keys, credentials or signing secrets, generate replacement keys for existing installations, or claim signing/notarisation that did not occur. If credentials, toolchain or hardware are unavailable, report the blocker rather than invent results.
- For Sparkle releases, sign the exact final ZIP and feed using the established tooling; verify archive signature, version/build, checksum, download URL and deployed HTTPS feed. Keep previous entries intact. Distinguish ad hoc macOS signing from Sparkle signing and Apple notarisation.

## Project-specific requirements

- Treat the master ROM library as source of truth. Copy by default; never remove originals as a side effect. Never silently overwrite or delete games. Use reviewed previews, explicit confirmation, staged transfers and integrity checks before exposing a completed file. Check free space, handle disconnect/cancel/failure safely and report verification fallback.
- Bind queued transfers to verified device/source identities and explicit destination paths. Offline sources and devices are unavailable, not empty; preserve cached inventories, queue state and per-device folder mappings. Reject path traversal, unsafe symlinks and operations outside confirmed managed directories.
- Preserve ES-DE-compatible layouts and configurable Cocoon mappings. Support Retroid Pocket Nova and AYN Thor as primary validation targets; do not claim compatibility with untested models. Preserve multi-file and multi-disc dependencies, Unicode and spaces in names; exclude macOS metadata, saves, save states, emulator settings and unrelated files.
- Use authorised ADB without root or routine admin access; distinguish missing, unauthorised and disconnected devices. Do not bundle ADB until redistribution terms are checked. Never run writes against real handhelds or the master SSD during automated tests.
- Keep add-only sync as default, mirror mode explicit and previewed. No automatic destructive sync or unattended queue start on reconnect. Do not implement ROM/BIOS downloads, emulators, frontend replacement, emulator installation or save sync.
- Add testable service boundaries, mocked ADB transports and disposable filesystem fixtures. Test conflicts, cancellation, insufficient space, identity mismatch, offline caches, migrations and multi-device selection as each feature ships. Run scripts/test.sh, scripts/build-app.sh and scripts/package-dmg.sh. Consult docs/DEVELOPMENT.md, CHANGELOG.md and docs/RELEASING.md. Use a fresh OUTPOST_OUTPUT_DIR for subsequent builds. Manual tests use approved disposable paths and hardware.

## Outpost release policy

- From 0.0.1, provide repeatable packaging, installable DMG, signed Sparkle ZIP, GitHub release, HTTPS Pages appcast and secure persistent signing identity. Preserve com.matthewjrallen.outpost, its dedicated Keychain account and the feed at https://matthewjrallen.github.io/outpost/appcast.xml. Verify the public key against Resources/Info.plist before staging. Keep private keys outside Git and PR workflows.
- Default versioned releases to pre-release pending explicit stable approval; publish only after PR merge and successful validation. Preserve established identity and support signed upgrade testing when a prior release exists. Do not select or change a licence without Matthew's approval.

- Increase CFBundleVersion strictly for each release. Match the three-component marketing version to the tag, notes and package names. Run scripts/stage-release.sh locally for signed review builds. Production publication requires the reviewed commit on main, the protected production environment and an explicit workflow dispatch. Preserve the stable and prerelease channels and previous signed assets.
- Require an atomic no-overwrite operation. Android Toybox mv -n alone leaves a race. Keep staged files private until verified. Test any storage fallback against concurrent conflicts and interruption before allowing it on real hardware.
