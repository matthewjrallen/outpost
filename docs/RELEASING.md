# Releasing Outpost

Outpost uses bundle identifier `com.matthewjrallen.outpost`, marketing version `0.0.1`, build `1` and the permanent [Pages feed](https://matthewjrallen.github.io/outpost/appcast.xml). Increase both version and build for each release. Keep the same bundle identifier, signing identity and feed. Use a versioned branch and PR. The first release defaults to the prerelease channel. Stable releases require Matthew’s explicit approval.

## Identity and recovery

The dedicated Sparkle EdDSA identity was provisioned in the login Keychain under `com.matthewjrallen.outpost`. The public key is in `Resources/Info.plist`. After SwiftPM resolution, check the identity on the trusted Mac.

```sh
tools=.build/artifacts/outpost/Sparkle/bin
"$tools/generate_keys" --account com.matthewjrallen.outpost -p
plutil -extract SUPublicEDKey raw Resources/Info.plist
```

The two values must match. Keep an encrypted offline backup. Mount a dedicated encrypted volume, set `umask 077` and export with `"$tools/generate_keys" --account com.matthewjrallen.outpost -x /Volumes/OutpostBackup/signing-seed`. Unmount it after use. On a trusted replacement Mac import the original seed with `-f` in place of `-x` and compare the public key again. Never generate a replacement during a release. Keep the seed out of Git, logs and artifacts.

## Local staging

Run `OUTPOST_OUTPUT_DIR=dist/review scripts/stage-release.sh v0.0.1 prerelease` with an empty output directory. This runs tests, verifies the signing identity, builds both architectures, signs the app, packages the DMG and creates the ZIP. It checks both hashes, the ZIP metadata and EdDSA signatures on the final ZIP, notes and appcast. The local Pages snapshot is in `site/`. For later previews set `OUTPOST_PREVIOUS_SITE` to the extracted previous release snapshot. Retain prior entries and assets.

Apple signing is independent of Sparkle. Set `APPLE_SIGNING_IDENTITY` to a valid Developer ID Application identity and `APPLE_NOTARY_PROFILE` to a Keychain profile provisioned with `xcrun notarytool store-credentials` on a trusted Mac. The scripts use hardened runtime, sign nested code and submit, staple and validate the DMG before hashing. The default GitHub runner build uses ad-hoc signing. Gatekeeper may block it on other Macs. Use a provisioned signing runner for Developer ID distribution.

## After review and merge

1. In GitHub, set Pages source to GitHub Actions and enable HTTPS. Create a protected `production` environment restricted to main with required reviewers. Configure the `OUTPOST_SPARKLE_PRIVATE_KEY` environment secret from the encrypted backup using `gh secret set OUTPOST_SPARKLE_PRIVATE_KEY --env production < /Volumes/OutpostBackup/signing-seed`. Keep this environment unavailable to PR jobs.
2. Merge the reviewed release PR using a merge or squash commit containing the version bump. Confirm the main build passed. Fetch main and run `scripts/verify-release-commit.sh <merge-sha> v0.0.1`. Confirm the approved commit is still the tip of main.
3. Dispatch `gh workflow run release.yml --ref main -f tag=v0.0.1 -f channel=prerelease`. Approve the protected environment only for the reviewed commit. Publication is manual. For a future stable release, set `OUTPOST_STABLE_APPROVED=true` in production only after explicit approval and select the stable channel.
4. The workflow verifies the merged PR, stages the assets, creates the matching tag and publishes a draft as a pre-release. Pages deploys the signed snapshot. Check the run with `gh run watch <run-id> --exit-status`. The final job verifies the hosted feed, notes, public key, ZIP signature and both SHA-256 checksums.
5. Install the DMG on a disposable test Mac. Check the update preferences and both channels. For later releases test upgrading from a prior signed installation and confirm settings survive.

If publication stops, check the tag, draft and uploaded assets before retrying. Preserve published assets and tags. For a failed Pages deployment, redeploy the verified snapshot from the existing release and repeat public verification. Never substitute a local review build.
