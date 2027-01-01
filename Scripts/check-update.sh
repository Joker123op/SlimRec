#!/bin/bash
# Read-only. Compare the actual signed app bundles, never their names alone.
set -euo pipefail
source "$(dirname "$0")/release-signing.sh"
if [[ $# != 1 && $# != 2 ]]; then
    echo "Usage: $0 [previous/SlimRec.app] current/SlimRec.app" >&2
    exit 2
fi
for app in "$@"; do
    slimrec_verify_distribution "$app"
    version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
    build="$(/usr/bin/plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")"
    echo "SlimRec $version ($build) · 签名、应用标识和发行证书匹配"
done
if [[ $# == 2 ]]; then
    if /usr/bin/cmp -s "$1/Contents/MacOS/SlimRec" "$2/Contents/MacOS/SlimRec"; then
        echo '两个可执行文件相同，无法验证跨构建更新。' >&2
        exit 1
    fi
    previous="$(slimrec_designated_requirement "$1")"
    current="$(slimrec_designated_requirement "$2")"
    [[ -n "$previous" && -n "$current" ]] || exit 1
    /usr/bin/codesign --verify --strict -R="$previous" "$2"
    /usr/bin/codesign --verify --strict -R="$current" "$1"
    echo "两个版本互相满足签名要求。此检查不会读取或更改系统隐私授权。"
fi
