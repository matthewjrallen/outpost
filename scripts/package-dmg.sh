#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

output=${OUTPOST_OUTPUT_DIR:-dist}
app="$output/Outpost.app"
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
name="Outpost-$version.dmg"
[[ ! -e "$output/$name" ]] || { echo "Preserving existing $output/$name." >&2; exit 1; }

staging=$(mktemp -d "$output/.dmg.XXXXXX")
trap 'rm -rf "$staging"' EXIT
mkdir "$staging/volume"
codesign --verify --deep --strict "$app"
ditto "$app" "$staging/volume/Outpost.app"
ln -s /Applications "$staging/volume/Applications"
cp "docs/releases/$version.html" "$staging/volume/Release Notes.html"
hdiutil create -quiet -fs HFS+ -volname Outpost -srcfolder "$staging/volume" -format UDZO "$staging/$name"

if [[ -n ${APPLE_SIGNING_IDENTITY:-} ]]; then
    codesign --force --timestamp --sign "$APPLE_SIGNING_IDENTITY" "$staging/$name"
    if [[ -n ${APPLE_NOTARY_PROFILE:-} ]]; then
        xcrun notarytool submit "$staging/$name" --keychain-profile "$APPLE_NOTARY_PROFILE" --wait
        xcrun stapler staple "$staging/$name"
        xcrun stapler validate "$staging/$name"
    fi
fi

hdiutil verify -quiet "$staging/$name"
(cd "$staging" && shasum -a 256 "$name" > SHA256SUMS.txt)
mv "$staging/$name" "$staging/SHA256SUMS.txt" "$output/"
