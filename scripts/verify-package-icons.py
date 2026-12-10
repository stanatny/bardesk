#!/usr/bin/env python3
"""核对实际分发包中的应用图标与 DMG 卷图标，不启动应用或操作 Finder。"""

import os
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def run(*arguments):
    result = subprocess.run(arguments, check=True, capture_output=True)
    return result.stdout


def verify_icns(icon, scratch):
    data = icon.read_bytes()
    if len(data) < 8 or data[:4] != b"icns" or struct.unpack(">I", data[4:8])[0] != len(data):
        raise ValueError(f"Invalid ICNS data: {icon}")
    # 文件存在不代表 macOS 能解码；用系统图像工具实际导出一张图。
    decoded = scratch / "decoded-icon.png"
    run("sips", "-s", "format", "png", str(icon), "--out", str(decoded))
    if decoded.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"macOS could not decode icon: {icon}")


def verify_app(app, scratch):
    with (app / "Contents/Info.plist").open("rb") as source:
        info = plistlib.load(source)
    name = info.get("CFBundleIconFile", "")
    if not name or Path(name).name != name:
        raise ValueError(f"Missing or invalid CFBundleIconFile: {app}")
    if not name.endswith(".icns"):
        name += ".icns"
    verify_icns(app / "Contents/Resources" / name, scratch)


def existing_mount(package):
    # 复用调用者已经挂载的同一实包，验证结束时不卸载调用者的卷。
    images = plistlib.loads(run("hdiutil", "info", "-plist")).get("images", [])
    for image in images:
        if Path(image.get("image-path", "")).resolve() != package:
            continue
        for entity in image.get("system-entities", []):
            if entity.get("mount-point"):
                return Path(entity["mount-point"])
    return None


def verify_package(package, scratch):
    if package.suffix == ".app":
        verify_app(package, scratch)
    elif package.suffix == ".zip":
        extracted = scratch / "extracted"
        run("ditto", "-x", "-k", str(package), str(extracted))
        verify_app(extracted / "bardesk.app", scratch)
    elif package.suffix == ".dmg":
        mount = existing_mount(package)
        owns_mount = mount is None
        if owns_mount:
            mount = scratch / "mounted"
            mount.mkdir()
            run("hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", str(mount), str(package))
        try:
            verify_app(mount / "bardesk.app", scratch)
            verify_icns(mount / ".VolumeIcon.icns", scratch)
            finder_info = bytes.fromhex(run("xattr", "-px", "com.apple.FinderInfo", str(mount)).decode())
            if len(finder_info) < 10 or not struct.unpack(">H", finder_info[8:10])[0] & 0x0400:
                raise ValueError("DMG volume has no custom-icon Finder flag")
        finally:
            if owns_mount:
                run("hdiutil", "detach", str(mount))
    else:
        raise ValueError(f"Unsupported package type: {package}")


def main():
    if len(sys.argv) != 2:
        raise ValueError("Usage: verify-package-icons.py <bardesk.app|package.zip|package.dmg>")
    package = Path(sys.argv[1]).resolve(strict=True)
    local = Path(__file__).resolve().parent.parent / ".local"
    local.mkdir(exist_ok=True)
    scratch = Path(tempfile.mkdtemp(prefix="package-icons-", dir=local))
    try:
        verify_package(package, scratch)
    finally:
        # 卸载失败时保留工作目录，避免递归清理仍挂载的文件系统。
        if not os.path.ismount(scratch / "mounted"):
            shutil.rmtree(scratch)
    print(f"Verified package icons: {package.name}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        if isinstance(error, subprocess.CalledProcessError):
            print(error.stderr.decode(errors="replace"), file=sys.stderr)
        sys.exit(1)
