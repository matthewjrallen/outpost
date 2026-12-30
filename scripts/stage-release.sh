#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
plist=Resources/Info.plist
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")
key=$(plutil -extract SUPublicEDKey raw "$plist")
account=com.matthewjrallen.outpost
repo=matthewjrallen/outpost
tag=${1:?Pass vVERSION}
channel=${2:-prerelease}
[[ "$tag" == "v$version" && "$build" =~ ^[1-9][0-9]*$ ]]
[[ "$channel" == prerelease || "$channel" == stable ]]
[[ "$channel" != stable || ${OUTPOST_STABLE_APPROVED:-} == true ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == "$account" ]]
base=https://matthewjrallen.github.io/outpost/
[[ "$(plutil -extract SUFeedURL raw "$plist")" == "${base}appcast.xml" ]]
output=${OUTPOST_OUTPUT_DIR:-dist}
export OUTPOST_OUTPUT_DIR="$output"
name="Outpost-$version"
site="$output/site"
[[ ! -e "$site" && ! -e "$output/$name.zip" ]]
signing_key=${OUTPOST_SPARKLE_PRIVATE_KEY:-}
unset OUTPOST_SPARKLE_PRIVATE_KEY
scripts/test.sh
tools="$PWD/.build/artifacts/outpost/Sparkle/bin"
sign() {
    if [[ -n "$signing_key" ]]; then
        printf '%s\n' "$signing_key" | "$tools/$1" --ed-key-file - "${@:2}"
    else
        "$tools/$1" --account "$account" "${@:2}"
    fi
}
mkdir -p "$output"
work=$(mktemp -d "$output/.stage.XXXXXX")
trap 'rm -rf "$work"' EXIT
printf 'Outpost signing identity check\n' > "$work/check"
signature=$(sign sign_update -p "$work/check")
swift scripts/verify-signature.swift "$key" "$signature" "$work/check"
scripts/build-app.sh
scripts/package-dmg.sh
ditto -c -k --sequesterRsrc --keepParent "$output/Outpost.app" "$output/$name.zip"
(cd "$output" && shasum -a 256 "$name.zip" >> SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
mkdir "$work/site" "$work/updates"
if [[ -n ${OUTPOST_PREVIOUS_SITE:-} ]]; then
    ditto "$OUTPOST_PREVIOUS_SITE" "$work/site"
    sign sign_update --verify "$work/site/appcast.xml"
    cp "$work/site/appcast.xml" "$work/updates/"
fi
cp "$output/$name.zip" "$work/updates/"
cp "docs/releases/$version.html" "$work/updates/$name.html"
sign generate_appcast --maximum-versions 0 --maximum-deltas 0 --channel "$channel" \
    --download-url-prefix "https://github.com/$repo/releases/download/$tag/" \
    --release-notes-url-prefix "$base" --versions "$build" "$work/updates"
cp "$work/updates/appcast.xml" "$work/updates/$name.html" "$work/site/"
cp "$output/SHA256SUMS.txt" "$work/site/$name-SHA256SUMS.txt"
printf '%s\n' "$key" > "$work/site/outpost-ed25519.pub"
cp docs/index.html "$work/site/"
sign sign_update --verify "$work/site/appcast.xml"
python3 scripts/verify-feed.py --site "$work/site" --key "$key" --version "$version" \
    --build "$build" --channel "$channel" --archive "$output/$name.zip"
mv "$work/site" "$site"
cp "docs/releases/$version.md" "$output/ReleaseNotes.md"
