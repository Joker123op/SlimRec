#!/bin/bash
# Sourced by the maintainer build and by the read-only upgrade checker.
# These are public fingerprints. macOS uses the SHA-1 selector for codesign.
# Check the full DER SHA-256 independently on the finished app.
readonly slimrec_id='io.github.joker123op.slimrec'
readonly slimrec_selector='E6D124963581F231421F6BC9EC39CDDA98499FDB'
readonly slimrec_cert_sha256='3970faf80d13654608b91db416e0b8b565401eb83aea7477899353a797bd8bc5'
# For this self-signed, non-CA certificate the default macOS requirement
# pins the certificate itself. Keep codesign’s default and check it below.
readonly slimrec_requirement="identifier \"$slimrec_id\" and certificate root = H\"$slimrec_selector\""

slimrec_check_identity() {
    if [[ -n "${CODE_SIGN_IDENTITY:-}" && "$CODE_SIGN_IDENTITY" != "$slimrec_selector" ]]; then
        echo '拒绝覆盖发行签名。自定义签名请使用 ./package_dmg.sh --local。' >&2
        return 1
    fi
    if ! /usr/bin/security find-identity -p codesigning |
        /usr/bin/awk -v expected="$slimrec_selector" 'toupper($2) == expected { found=1 } END { exit !found }'; then
        echo '未找到匹配的 SlimRec Developer 签名身份。检查登录钥匙串，不能退回临时签名。' >&2
        return 1
    fi
}

slimrec_sign_bundle() {
    local app="$1"
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == "$slimrec_id" ]] || {
        echo '应用标识已改变，停止签名。' >&2
        return 1
    }
    /usr/bin/codesign --force --sign "$slimrec_selector" --options runtime --timestamp=none \
        --entitlements Resources/SlimRec.entitlements "$app"
}

slimrec_designated_requirement() {
    /usr/bin/codesign -d -r- "$1" 2>&1 | /usr/bin/sed -n 's/^designated => //p'
}

slimrec_verify_distribution() (
    set -euo pipefail
    local app="$1" temp actual digest
    [[ -d "$app" && ! -L "$app" && -x "$app/Contents/MacOS/SlimRec" ]] || {
        echo '需要完整的 SlimRec.app。' >&2
        exit 1
    }
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == "$slimrec_id" ]] || {
        echo '应用标识与发行版不匹配。' >&2
        exit 1
    }
    /usr/bin/codesign --verify --strict --deep -R="$slimrec_requirement" "$app"
    temp="$(mktemp -d "${TMPDIR:-/tmp}/slimrec-verify.XXXXXXXX")"
    trap 'rm -rf "$temp"' EXIT
    /usr/bin/codesign -d --extract-certificates="$temp/cert" "$app" >/dev/null 2>&1
    digest="$(/usr/bin/shasum -a 256 "$temp/cert0" | /usr/bin/awk '{print $1}')"
    [[ "$digest" == "$slimrec_cert_sha256" ]] || {
        echo '签名证书指纹不匹配。' >&2
        exit 1
    }
    /usr/bin/openssl x509 -inform DER -in "$temp/cert0" -checkend 0 -noout >/dev/null || {
        echo '签名证书已过期或无法读取。' >&2
        exit 1
    }
    # Check the embedded policy too. Passing -R alone only checks today's signer.
    actual="$(slimrec_designated_requirement "$app")"
    [[ -n "$actual" ]] || { echo '缺少固定签名要求。' >&2; exit 1; }
    /usr/bin/csreq -r="$actual" -b "$temp/actual"
    /usr/bin/csreq -r="$slimrec_requirement" -b "$temp/expected"
    /usr/bin/cmp -s "$temp/expected" "$temp/actual" || {
        echo '此版本的身份验证规则发生了变化。' >&2
        exit 1
    }
)
