#!/bin/bash
# 构建 bardesk.app：SPM release 构建 → 组装 .app → ad-hoc 签名（自用无需付费证书）
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/bardesk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/bardesk "$APP/Contents/MacOS/bardesk"
for bundle in .build/release/*.bundle; do
  [ -d "$bundle" ] && cp -R "$bundle" "$APP/Contents/Resources/"
done
# 应用图标（icns 放在 Contents/Resources）
ICNS=".build/release/bardesk_bardesk.bundle/Contents/Resources/Resources/AppIcon.icns"
[ -f "$ICNS" ] && cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>bardesk</string>
  <key>CFBundleDisplayName</key><string>bardesk</string>
  <key>CFBundleIdentifier</key><string>com.stanatny.bardesk</string>
  <key>CFBundleExecutable</key><string>bardesk</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null
echo "Built $APP"
