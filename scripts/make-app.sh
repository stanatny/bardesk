#!/bin/bash
# 构建 bardesk.app：SPM release 构建 → 组装 .app → ad-hoc 签名（自用无需付费证书）
set -euo pipefail
cd "$(dirname "$0")/.."

if (( $# > 1 )) || [[ $# == 1 && "$1" != --release ]]; then
  echo 'Usage: make-app.sh [--release]' >&2; exit 2
fi
swift build -c release

# 版本号只从 git tag 读取（vX.Y.Z）：当前提交有 tag 就用 tag；
# 没有就沿用最近一个 tag 的版本号——不能回退到某个写死的旧版本号，
# 否则更新器会把这种构建当成可以「升级」到更老的正式版；一个 tag 都没有时是 0.0.0
VERSION=$(git describe --tags --exact-match 2>/dev/null | sed 's/^v//' || true)
VERSION=${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}
VERSION=${VERSION:-0.0.0}
REVISION=$(git rev-parse --short=8 HEAD 2>/dev/null || echo unknown)
if ! git diff --quiet HEAD --; then REVISION="${REVISION}+"; fi

APP="build/bardesk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/bardesk "$APP/Contents/MacOS/bardesk"
for bundle in .build/release/*.bundle; do
  [ -d "$bundle" ] && cp -R "$bundle" "$APP/Contents/Resources/"
done
# 应用图标（icns 放在 Contents/Resources）
# 应用图标：优先从构建出的资源包里取，兜底直接用源码树中的 icns（不同工具链的 bundle 布局可能不同）
ICNS=$(find -L "$APP/Contents/Resources" -name AppIcon.icns -print -quit)
[ -z "$ICNS" ] && ICNS="Sources/bardesk/Resources/AppIcon.icns"
[ -f "$ICNS" ] && cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"
[ -f "$APP/Contents/Resources/AppIcon.icns" ] || { echo "ERROR: AppIcon.icns missing"; exit 1; }

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>bardesk</string>
  <key>CFBundleDisplayName</key><string>bardesk</string>
  <key>CFBundleIdentifier</key><string>com.stanatny.bardesk</string>
  <key>CFBundleExecutable</key><string>bardesk</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>BardeskSourceRevision</key><string>$REVISION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict></plist>
PLIST

if [[ ${1:-} == --release ]]; then
  hash=$(python3 -B scripts/quota_service.py --install "$APP")
  plutil -insert BardeskQuotaServiceHash -string "$hash" "$APP/Contents/Info.plist"
else
  plutil -insert BardeskDevelopmentBuild -bool true "$APP/Contents/Info.plist"
fi
# 只签最外层。已单独封装的额度服务必须原样保留。
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
