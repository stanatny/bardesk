#!/bin/bash
# 构建并打包可分发的 zip：dist/bardesk-<版本>-macOS-arm64.zip（ad-hoc 签名，无需 Apple 证书）
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/make-app.sh >/dev/null
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" build/bardesk.app/Contents/Info.plist)
mkdir -p dist
ZIP="dist/bardesk-${VERSION}-macOS-arm64.zip"
rm -f "$ZIP" "$ZIP.sha256"
# ditto 保留 bundle 结构、扩展属性与软链接（不要用 zip -r）
ditto -c -k --sequesterRsrc --keepParent build/bardesk.app "$ZIP"
python3 scripts/verify-package-icons.py "$ZIP"
# 校验文件只记录文件名，用户下载后可直接 shasum -a 256 -c
(cd dist && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
echo "Packaged $ZIP"
cat "$ZIP.sha256"
