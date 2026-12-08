#!/bin/bash
# 构建并安装到 /Applications/bardesk.app，然后启动
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/make-app.sh
pkill -x bardesk 2>/dev/null || true
sleep 0.5
rm -rf /Applications/bardesk.app
cp -R build/bardesk.app /Applications/bardesk.app
open /Applications/bardesk.app
echo "Installed /Applications/bardesk.app (logs: ~/Library/Logs/bardesk/bardesk.log)"
