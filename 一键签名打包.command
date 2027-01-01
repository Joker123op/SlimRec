#!/bin/bash
# Maintainer entry point. The signing key stays in the macOS Keychain.
set -euo pipefail
cd "$(dirname "$0")"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
echo "SlimRec · 固定签名打包"
if /bin/bash ./package_dmg.sh; then
    echo "完成。安装包已保存到项目的 build 文件夹。"
    status=0
else
    status=$?
    echo "打包失败。请检查上方错误，勿分发之前生成的文件。" >&2
fi
if [[ -t 0 ]]; then read -r -p "按回车键关闭…" _ || true; fi
exit "$status"
