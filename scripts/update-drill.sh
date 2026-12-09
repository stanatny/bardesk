#!/bin/bash
# 静默更新流程的端到端演练（T11）。先在仓库里 ./scripts/make-app.sh 产出 build/bardesk.app。
#
# 场景：
#   A  正常更新：发现 → 下载 → 校验 → 替换 → 重启；之后再用 LaunchServices 启动一次替换后的 app
#   B  校验和被篡改：中止安装，保持旧版
#   C  运行位置只读：提示而不安装
#   D  换包之后失败：回滚到旧版并重新启动
#   E  新包移入失败：回滚到旧版并重新启动
#   F  draft 发布：不提示
#   Q  下载隔离标记：带标记的更新包解压后仍带标记，替换脚本的清除步骤能去掉它，之后可经 LaunchServices 启动
#
# 演练副本一律用独立的设置套件与指定屏幕，不读写用户真实设置，也不会常驻。
# 用法：scripts/update-drill.sh [HTTP 端口，默认 8765]
# 核对：python3 scripts/verify-update-drill.py build/update-drill
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD/build/update-drill"
APP_SRC="$PWD/build/bardesk.app"
PORT="${1:-8765}"
LOGDIR="$HOME/Library/Logs/bardesk"
NEW_VERSION=0.2.0
OLD_VERSION=0.1.2
BIN_REL="Contents/MacOS/bardesk"
API="http://127.0.0.1:$PORT/api"

[ -d "$APP_SRC" ] || { echo "missing $APP_SRC; run ./scripts/make-app.sh first"; exit 1; }
lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1 && { echo "port $PORT is in use"; exit 1; }

# 演练期间把已有的替换脚本日志挪开，结束时还原
mkdir -p "$ROOT"
[ -f "$LOGDIR/update.log" ] && mv "$LOGDIR/update.log" "$ROOT/update.log.before"
restore_update_log() {
  [ -f "$ROOT/update.log.before" ] && mv "$ROOT/update.log.before" "$LOGDIR/update.log"
}
rm -rf "$ROOT/release" "$ROOT/serve" "$ROOT/cases" "$ROOT/http.log"
mkdir -p "$ROOT/release" "$ROOT/serve/api/good" "$ROOT/serve/api/bad" "$ROOT/cases"

make_app_version() {
  rm -rf "$1"; mkdir -p "$(dirname "$1")"
  cp -R "$APP_SRC" "$1"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $2" -c "Set :CFBundleVersion $2" "$1/Contents/Info.plist" >/dev/null
  codesign --force --deep --sign - "$1" 2>/dev/null
}

version_of() {
  /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$1/Contents/Info.plist" 2>/dev/null || echo "missing"
}

quarantined_count() {
  find "$1" -xattrname com.apple.quarantine 2>/dev/null | wc -l | tr -d ' '
}

# run_app <超时秒> <命令…>：运行一个演练副本，到点仍未退出就终止并返回 124
run_app() {
  local limit=$1; shift
  "$@" >/dev/null 2>&1 &
  local pid=$! n=0
  while kill -0 "$pid" 2>/dev/null && [ "$n" -lt $((limit * 2)) ]; do sleep 0.5; n=$((n + 1)); done
  if kill -0 "$pid" 2>/dev/null; then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 124; fi
  wait "$pid" 2>/dev/null; return $?
}

# wait_relaunch <超时秒>：等替换脚本重新启动的那个进程退出。它的进程号写在脚本日志里，
# 不用 pgrep 按路径找——路径同时也是本脚本与替换脚本自身的参数，会误匹配。
wait_relaunch() {
  local n=0 pid=""
  while [ -z "$pid" ] && [ "$n" -lt 40 ]; do
    pid=$(sed -n 's/.*relaunched pid=\([0-9]*\).*/\1/p' "$LOGDIR/update.log" 2>/dev/null | tail -1)
    [ -z "$pid" ] && { sleep 0.5; n=$((n + 1)); }
  done
  # 没有替换脚本日志（校验没过、位置不可写或没有更新）时不存在重新启动的进程；
  # 该装却没装的情况由 verify 脚本按版本、脚本日志和启动记录判出来，这里不重复报错
  [ -z "$pid" ] && { echo "   没有触发替换脚本（没有重新启动的进程）"; return 0; }
  n=0
  while kill -0 "$pid" 2>/dev/null && [ "$n" -lt $(( $1 * 2 )) ]; do sleep 0.5; n=$((n + 1)); done
  if kill -0 "$pid" 2>/dev/null; then echo "   !! 重新启动的进程 ${pid} 没有按时退出"; return 124; fi
  return 0
}

debug_env() {
  env -i HOME="$HOME" PATH="${PATH:-/usr/bin:/bin:/usr/sbin:/sbin}" TMPDIR="${TMPDIR:-/tmp}" LANG="${LANG:-zh_CN.UTF-8}" USER="$(id -un)" "$@"
}

common=(BARDESK_DEFAULTS_SUITE=bardesk.debug.update BARDESK_SCREEN=0 BARDESK_PINNED=0 BARDESK_UPDATE_NOW=1 BARDESK_UPDATE_REOPEN=exec)

collect() {
  [ -f "$LOGDIR/update.log" ] && mv "$LOGDIR/update.log" "$1/update.log"
  awk -v s="$2" '$0 >= s' "$LOGDIR/bardesk.log" | grep -E "update|launch version|installer|quarantin" > "$1/bardesk-update.log"
  echo "   app 版本: $(version_of "$1/apps/bardesk.app")"
  local leftovers; leftovers=$(ls -d "$1"/apps/.bardesk-* 2>/dev/null | tr '\n' ' ')
  [ -n "$leftovers" ] && echo "   !! 残留暂存目录: ${leftovers}" || echo "   暂存目录已清理"
  [ -f "$1/update.log" ] && sed 's/^/   [脚本] /' "$1/update.log"
  grep -h . "$1/bardesk-update.log" 2>/dev/null | cut -c12-230 | sed 's/^/   [应用] /'
}

echo "== 准备发布包 v$NEW_VERSION"
make_app_version "$ROOT/release/bardesk.app" "$NEW_VERSION"
ZIP="bardesk-$NEW_VERSION-macOS-arm64.zip"
(cd "$ROOT/release" && ditto -c -k --sequesterRsrc --keepParent bardesk.app "$ZIP" \
  && shasum -a 256 "$ZIP" > "$ZIP.sha256")
cp "$ROOT/release/$ZIP" "$ROOT/release/$ZIP.sha256" "$ROOT/serve/api/good/"
cp "$ROOT/release/$ZIP" "$ROOT/serve/api/bad/"
python3 - "$ROOT" "$PORT" "$NEW_VERSION" <<'PY'
import json, os, sys
root, port, version = sys.argv[1], sys.argv[2], sys.argv[3]
name = f"bardesk-{version}-macOS-arm64.zip"
def assets(folder):
    out = []
    for suffix in ("", ".sha256"):
        path = os.path.join(root, "serve", "api", folder, name + suffix)
        out.append({"name": name + suffix, "size": os.path.getsize(path),
                    "browser_download_url": f"http://127.0.0.1:{port}/api/{folder}/{name}{suffix}"})
    return out
base = {"tag_name": f"v{version}", "draft": False, "prerelease": False,
        "body": f"- bardesk {version}\n- 演练用的更新内容第二行", "assets": assets("good")}
api_dir = os.path.join(root, "serve", "api")
# 篡改：校验和的前两位换掉，保持格式合法
digest, rest = open(os.path.join(api_dir, "good", name + ".sha256")).read().split(maxsplit=1)
flipped = ("0" if digest[0] != "0" else "1") * 2 + digest[2:]
open(os.path.join(api_dir, "bad", name + ".sha256"), "w").write(f"{flipped}  {rest}")
for file_name, payload in (("good.json", base), ("bad.json", {**base, "assets": assets("bad")}), ("draft.json", {**base, "draft": True})):
    with open(os.path.join(api_dir, file_name), "w") as handle:
        json.dump(payload, handle, ensure_ascii=False)
PY
cat "$ROOT/release/$ZIP.sha256"; cat "$ROOT/serve/api/bad/$ZIP.sha256"

python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$ROOT/serve" > "$ROOT/http.log" 2>&1 &
HTTP_PID=$!
cleanup() {
  kill "$HTTP_PID" 2>/dev/null
  pkill -f "update-drill/cases/" 2>/dev/null
  restore_update_log
}
trap cleanup EXIT
for i in $(seq 1 50); do curl -fs -o /dev/null "$API/good.json" && break; sleep 0.2; done

# run_case <名称> <接口 json> [额外环境变量…]
run_case() {
  local name="$1" api="$2"; shift 2
  local dir="$ROOT/cases/$name"
  make_app_version "$dir/apps/bardesk.app" "$OLD_VERSION"
  local started; started=$(date "+%Y-%m-%d %H:%M:%S")
  echo "-- 场景 $name"
  run_app 60 debug_env "${common[@]}" BARDESK_UPDATE_API_URL="$API/$api.json" BARDESK_UPDATE_AUTO_INSTALL=1 \
      BARDESK_UPDATE_SHOW_WINDOW=1 "BARDESK_UPDATE_WINDOW_CAPTURE=$dir/update-window.png" BARDESK_EXIT_AFTER=22 "$@" \
      "$dir/apps/bardesk.app/$BIN_REL"
  local status=$?
  echo "   旧进程退出码: ${status}"
  wait_relaunch 60
  sleep 1
  collect "$dir" "$started"
}

# 经 LaunchServices 启动某个演练副本（等同用户双击或登录项启动），等待它自行退出
launch_services() {
  local dir="$1" started; started=$(date "+%Y-%m-%d %H:%M:%S")
  open --env BARDESK_DEFAULTS_SUITE=bardesk.debug.update --env BARDESK_SCREEN=0 --env BARDESK_PINNED=0 \
       --env "BARDESK_UPDATE_API_URL=$API/good.json" --env BARDESK_UPDATE_NOW=1 --env BARDESK_EXIT_AFTER=7 \
       "$dir/apps/bardesk.app" 2>&1 | sed 's/^/   open: /'
  # 经 LaunchServices 启动的进程拿不到进程号：它 1 秒后检查更新、7 秒后自行退出，这里等够
  sleep 10
  awk -v s="$started" '$0 >= s' "$LOGDIR/bardesk.log" | grep -E "launch version|up to date" | cut -c12-200 | sed 's/^/   [LS 启动] /' > "$dir/launch-services.log"
  cat "$dir/launch-services.log"
}

run_case A-normal good
echo "-- 场景 A 的补充：经 LaunchServices 启动替换后的 app"
launch_services "$ROOT/cases/A-normal"
run_case B-tampered bad
run_case D-rollback-post-swap good BARDESK_UPDATE_FAULT=post-swap
run_case E-rollback-swap good BARDESK_UPDATE_FAULT=swap
run_case F-draft draft

echo "-- 场景 C-readonly：上级目录只读"
dir="$ROOT/cases/C-readonly"
make_app_version "$dir/apps/bardesk.app" "$OLD_VERSION"
chmod 555 "$dir/apps"
started=$(date "+%Y-%m-%d %H:%M:%S")
run_app 40 debug_env "${common[@]}" BARDESK_UPDATE_API_URL="$API/good.json" BARDESK_UPDATE_AUTO_INSTALL=1 \
    BARDESK_UPDATE_SHOW_WINDOW=1 "BARDESK_UPDATE_WINDOW_CAPTURE=$dir/update-window.png" BARDESK_EXIT_AFTER=10 \
    "$dir/apps/bardesk.app/$BIN_REL"
chmod 755 "$dir/apps"
collect "$dir" "$started"

echo "-- 场景 Q-quarantine：带下载隔离标记的更新包"
dir="$ROOT/cases/Q-quarantine"
make_app_version "$dir/stage/bardesk.app" "$NEW_VERSION"
# 模拟「从网上下载的包」：整个 bundle 带隔离标记，ditto 会把扩展属性一起打进 zip
find "$dir/stage/bardesk.app" -exec xattr -w com.apple.quarantine "0083;6790abcd000;Safari;00000000;Google Chrome;AAAAAA" {} +
(cd "$dir/stage" && ditto -c -k --sequesterRsrc --keepParent bardesk.app update.zip)
ditto -x -k "$dir/stage/update.zip" "$dir/stage/extract"
before=$(quarantined_count "$dir/stage/extract/bardesk.app")
xattr -dr com.apple.quarantine "$dir/stage/extract/bardesk.app" 2>/dev/null
after=$(quarantined_count "$dir/stage/extract/bardesk.app")
mkdir -p "$dir/apps"
mv "$dir/stage/extract/bardesk.app" "$dir/apps/bardesk.app"
echo "   解压后带隔离标记的文件数: ${before}；清除后: ${after}"
printf 'quarantined_before=%s quarantined_after=%s\n' "$before" "$after" > "$dir/quarantine.txt"
launch_services "$dir"

echo "== 演练结束，产物在 $ROOT"
echo "核对：python3 scripts/verify-update-drill.py build/update-drill"
