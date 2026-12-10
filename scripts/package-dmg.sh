#!/bin/bash
# 构建并打包 DMG（拖拽安装窗口）：dist/bardesk-<版本>-macOS-arm64.dmg
# 依赖 dmgbuild（通过 uvx 自动获取），不依赖 Finder 自动化，可在 CI 运行
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/make-app.sh >/dev/null
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" build/bardesk.app/Contents/Info.plist)
mkdir -p dist
DMG="dist/bardesk-${VERSION}-macOS-arm64.dmg"
rm -f "$DMG" "$DMG.sha256"
DMGBUILD="dmgbuild"
command -v dmgbuild >/dev/null 2>&1 || { command -v uvx >/dev/null 2>&1 && DMGBUILD="uvx --from dmgbuild dmgbuild" || DMGBUILD="python3 -m dmgbuild"; }
$DMGBUILD -s packaging/dmg/settings.py -D app=build/bardesk.app -D bg=packaging/dmg/background.png -D version="$VERSION" bardesk "$DMG"
python3 scripts/verify-package-icons.py "$DMG"
(cd dist && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "Packaged $DMG"
