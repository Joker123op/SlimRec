#!/bin/bash
# Build a self-contained macOS bundle, without installing or launching it.
set -euo pipefail
cd "$(dirname "$0")"
root="$(pwd -P)"
config="${1:-release}"
case "$config" in
    release) flags=(-O -whole-module-optimization) ;;
    debug) flags=(-Onone -g) ;;
    *) echo 'Usage: ./build_app.sh [release|debug]' >&2; exit 2 ;;
esac
sdk="$(bash Scripts/sdk-path.sh)"
mkdir -p build
stage="$(mktemp -d "$root/build/.app.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/PrismRec.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
echo "Building PrismRec for Apple Silicon ($config) using $sdk"
sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Sources/PrismRec -type f -name '*.swift' -print0 | LC_ALL=C sort -z)

# The Swift 6 toolchain compiles this code in Swift 5 language mode.
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
    -sdk "$sdk" -parse-as-library "${flags[@]}" \
    -module-cache-path "${CLANG_MODULE_CACHE_PATH:-$root/build/ModuleCache}" \
    -framework AppKit -framework ApplicationServices -framework SwiftUI \
    -framework ScreenCaptureKit -framework AVFoundation -framework AVFAudio -framework AVKit \
    -framework VideoToolbox -framework CoreAudio -framework CoreMedia -framework CoreMediaIO \
    -framework CoreVideo -framework CoreImage -framework Metal -framework IOKit -framework Carbon \
    -framework Security -framework UserNotifications -framework ServiceManagement -framework Quartz \
    "${sources[@]}" -o "$app/Contents/MacOS/PrismRec"

plutil -lint Resources/Info.plist Resources/PrismRec.entitlements Resources/*.lproj/*.strings
cp -X Resources/Info.plist "$app/Contents/"
cp -X LICENSE NOTICE.md "$resources/"
for lang in en zh-Hans zh-Hant; do
    mkdir "$resources/$lang.lproj"
    cp -X Resources/"$lang".lproj/*.strings "$resources/$lang.lproj/"
done

# Derive all icon sizes from the checked-in source image.
icons="$stage/AppIcon.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Resources/AppIcon.png --out "$icons/icon_${size}x$size.png" >/dev/null
    twice=$((size * 2))
    sips -z "$twice" "$twice" Resources/AppIcon.png --out "$icons/icon_${size}x$size@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$resources/AppIcon.icns"

identity="${CODE_SIGN_IDENTITY:--}"
signing=(--force --sign "$identity" --entitlements Resources/PrismRec.entitlements)
if [[ "$identity" != '-' ]]; then
    signing+=(--options runtime --timestamp)
fi
codesign "${signing[@]}" "$app"
codesign --verify --strict --verbose=2 "$app"

# Retain a previous working build until its replacement passes verification.
target="$root/build/PrismRec.app"
if [[ -e "$target" ]]; then
    [[ -f "$target/Contents/MacOS/PrismRec" && ! -L "$target" ]] || {
        echo "Refusing to replace an unrelated path at $target" >&2
        exit 1
    }
    mv "$target" "$stage/previous.app"
fi
if ! mv "$app" "$target"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$target"; fi
    exit 1
fi
echo "Built $target"
