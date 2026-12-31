#!/bin/bash
# Create a local image using a freshly built bundle. This does not notarize it.
set -euo pipefail
cd "$(dirname "$0")"
root="$(pwd -P)"
bash ./build_app.sh release
app="$root/build/PrismRec.app"
codesign --verify --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid app version" >&2; exit 1; }
output="$root/build/PrismRec-$version-arm64.dmg"
stage="$(mktemp -d "$root/build/.image.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/volume"
ditto --norsrc --noextattr "$app" "$stage/volume/PrismRec.app"
codesign --verify --strict "$stage/volume/PrismRec.app"
cp -X LICENSE NOTICE.md "$stage/volume/"
ln -s /Applications "$stage/volume/Applications"
image="$stage/PrismRec.dmg"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "PrismRec $version" -srcfolder "$stage/volume" "$image"
for attempt in 1 2 3; do
    if hdiutil verify "$image"; then
        mv -f "$image" "$output"
        echo "Verified $output"
        shasum -a 256 "$output"
        exit 0
    fi
    if [[ "$attempt" -lt 3 ]]; then sleep 1; fi
done
echo "Disk image verification failed after 3 attempts." >&2
exit 1
