#!/bin/bash
# Distribution builds require SlimRec's pinned signing identity. No notarization.
set -euo pipefail
cd "$(dirname "$0")"
root="$(pwd -P)"
[[ $# -le 1 ]] || { echo 'Usage: ./package_dmg.sh [--local]' >&2; exit 2; }
case "${1:-}" in
    '')
        source "$root/Scripts/release-signing.sh"
        bash ./build_app.sh distribution
        app="$root/build/distribution/SlimRec.app"
        suffix=''
        ;;
    --local)
        bash ./build_app.sh release
        app="$root/build/SlimRec.app"
        suffix='-local'
        ;;
    *) echo 'Usage: ./package_dmg.sh [--local]' >&2; exit 2 ;;
esac
codesign --verify --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid app version" >&2; exit 1; }
output="$root/build/SlimRec-$version-arm64$suffix.dmg"
stage="$(mktemp -d "$root/build/.image.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/volume"
ditto --norsrc --noextattr "$app" "$stage/volume/SlimRec.app"
if [[ -z "$suffix" ]]; then
    slimrec_verify_distribution "$stage/volume/SlimRec.app"
else
    codesign --verify --strict "$stage/volume/SlimRec.app"
fi
cp -X LICENSE NOTICE.md "$stage/volume/"
ln -s /Applications "$stage/volume/Applications"
image="$stage/SlimRec.dmg"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "SlimRec $version" -srcfolder "$stage/volume" "$image"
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
