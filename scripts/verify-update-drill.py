#!/usr/bin/env python3
"""核对静默更新演练（scripts/update-drill.sh）的结果：app 版本、脚本日志、应用日志与目录残留。

用法：python3 scripts/verify-update-drill.py build/update-drill
"""
import glob
import os
import plistlib
import re
import sys
import tempfile

ROOT = sys.argv[1]
NEW, OLD = "0.2.0", "0.1.2"
results = []


def read(case, name):
    path = os.path.join(ROOT, "cases", case, name)
    return open(path, errors="replace").read() if os.path.exists(path) else ""


def version(case):
    try:
        with open(os.path.join(ROOT, "cases", case, "apps", "bardesk.app", "Contents", "Info.plist"), "rb") as f:
            return plistlib.load(f).get("CFBundleShortVersionString")
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        return f"missing ({type(error).__name__})"


def launches(log):
    return re.findall(r"launch version=(\S+)", log)


def first_line(log, needle):
    return next((line[36:].strip() for line in log.splitlines() if needle in line), "找不到对应日志行")


def leftovers(case):
    return glob.glob(os.path.join(ROOT, "cases", case, "apps", ".bardesk-*"))


def temp_leftovers():
    roots = {tempfile.gettempdir(), "/tmp"}
    return [path for root in roots for path in glob.glob(os.path.join(root, "bardesk-update-*"))]


def check(name, ok, detail=""):
    results.append(ok)
    print(f"{'PASS' if ok else 'FAIL'}  {name}  {detail}")


# A 正常更新
script, app = read("A-normal", "update.log"), read("A-normal", "bardesk-update.log")
service = read("A-normal", "launch-services.log")
check("A app 被换成新版", version("A-normal") == NEW, f"version={version('A-normal')}")
check("A 脚本依次完成备份、移入、安装", all(k in script for k in ("previous version moved to backup", "new version moved into place", "update installed")))
check("A 应用日志：发现更新、校验通过、启动脚本、以新版重启并确认已是最新",
      "update available version=0.2.0" in app and "update prepared version=0.2.0" in app and "update installer started" in app
      and launches(app) == [OLD, NEW] and "update check: up to date current=0.2.0" in app,
      f"launches={launches(app)}")
check("A 替换后的 app 能经 LaunchServices 启动", f"launch version={NEW}" in service and "up to date" in service,
      first_line(service, "launch version"))
check("A 无暂存目录与临时工作目录残留", not leftovers("A-normal") and not temp_leftovers(),
      f"staging={leftovers('A-normal')} temp={temp_leftovers()}")

# B 校验和篡改
app, script = read("B-tampered", "bardesk-update.log"), read("B-tampered", "update.log")
check("B 校验和篡改：中止安装、保持旧版", version("B-tampered") == OLD and "checksumMismatch" in app and not script,
      first_line(app, "checksumMismatch"))
check("B 无暂存目录与临时工作目录残留", not leftovers("B-tampered") and not temp_leftovers(),
      f"staging={leftovers('B-tampered')} temp={temp_leftovers()}")

# C 只读位置
app, script = read("C-readonly", "bardesk-update.log"), read("C-readonly", "update.log")
check("C 运行位置只读：提示而不安装、脚本未启动", version("C-readonly") == OLD and "installable=false" in app and not script,
      first_line(app, "installable=false"))

# D / E 回滚
for case, marker, title in (("D-rollback-post-swap", "fault injected: post-swap failure", "D 换包之后失败"),
                            ("E-rollback-swap", "fault injected: swap failure", "E 新包移入失败")):
    script, app = read(case, "update.log"), read(case, "bardesk-update.log")
    check(f"{title}：回滚到旧版并重新启动", version(case) == OLD and marker in script
          and "rolled back to previous version" in script and launches(app) == [OLD, OLD],
          f"version={version(case)} launches={launches(app)}")
    check(f"{title}：无暂存目录残留", not leftovers(case), f"staging={leftovers(case)}")

# F draft
app, script = read("F-draft", "bardesk-update.log"), read("F-draft", "update.log")
check("F draft 发布不提示", version("F-draft") == OLD and f"update check: up to date current={OLD}" in app and not script,
      first_line(app, "up to date"))

# Q 隔离标记
values = dict(re.findall(r"(\w+)=(\d+)", read("Q-quarantine", "quarantine.txt")))
service = read("Q-quarantine", "launch-services.log")
check("Q 解压后的更新包带下载隔离标记", int(values.get("quarantined_before", "0")) > 0, str(values))
check("Q 脚本的清除步骤能去掉隔离标记", int(values.get("quarantined_before", "0")) > 0 and values.get("quarantined_after") == "0", str(values))
check("Q 清除后能经 LaunchServices 启动", f"launch version={NEW}" in service, first_line(service, "launch version"))

for case in ("A-normal", "C-readonly"):
    shot = os.path.join(ROOT, "cases", case, "update-window.png")
    check(f"{case} 更新窗口截图存在", os.path.exists(shot) and os.path.getsize(shot) > 5000,
          os.path.basename(shot) if os.path.exists(shot) else "missing")

print(f"\n{sum(results)}/{len(results)} 项通过")
sys.exit(0 if all(results) else 1)
