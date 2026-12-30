#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

output=${OUTPOST_OUTPUT_DIR:-dist}
plist=Resources/Info.plist
signing_identity=${APPLE_SIGNING_IDENTITY:--}
mkdir -p "$output"
[[ ! -e "$output/Outpost.app" ]] || { echo "Use a fresh output directory." >&2; exit 1; }
temporary=$(mktemp -d "$output/.build-app.XXXXXX")
trap 'rm -rf "$temporary"' EXIT
app="$temporary/Outpost.app"
contents="$app/Contents"
mkdir -p "$contents"/{MacOS,Resources,Frameworks}

build_system=xcode
if [[ $(swift build --help) == *swiftbuild* ]]; then
    build_system=swiftbuild
fi
build=(swift build --disable-sandbox --build-system "$build_system" -c release
    -Xswiftc -runtime-compatibility-version -Xswiftc none)

# Build slices separately so Apple Command Line Tools with Swift Build suffice.
for arch in arm64 x86_64; do
    "${build[@]}" --arch "$arch" --product Outpost
    bin=$("${build[@]}" --arch "$arch" --show-bin-path)
    cp "$bin/Outpost" "$temporary/Outpost-$arch"
done
lipo -create "$temporary"/Outpost-{arm64,x86_64} -output "$contents/MacOS/Outpost"

sparkle=".build/artifacts/outpost/Sparkle"
framework="$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
ditto "$framework" "$contents/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
cp "$plist" "$contents/Info.plist"
swift scripts/draw-icons.swift "$temporary/artwork"
iconutil --convert icns --output "$contents/Resources/Outpost.icns" "$temporary/artwork/Outpost.iconset"
architectures=$(lipo -archs "$contents/MacOS/Outpost")
[[ "$architectures" == "x86_64 arm64" || "$architectures" == "arm64 x86_64" ]]
plutil -lint "$contents/Info.plist"

sign=(codesign --force --sign "$signing_identity")
if [[ "$signing_identity" != '-' ]]; then sign+=(--timestamp --options runtime); fi
embedded="$contents/Frameworks/Sparkle.framework"
"${sign[@]}" "$embedded/Versions/Current/Autoupdate"
while IFS= read -r -d '' bundle; do "${sign[@]}" "$bundle"; done < <(
    find "$embedded/Versions" -depth -type d \( -name '*.app' -o -name '*.xpc' \) -print0
)
"${sign[@]}" "$embedded/Versions/Current"
"${sign[@]}" "$app"
codesign --verify --deep --strict "$app"

if [[ -e "$output/Outpost.app" ]]; then
    echo "Move the previous $output/Outpost.app before replacing it." >&2
    exit 1
fi
mv "$app" "$output/Outpost.app"
