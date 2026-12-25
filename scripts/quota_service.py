"""构建和验收独立的额度服务。组件身份变化可能要求用户重新授权，因此版本与主应用分开管理。"""

import argparse
import os
import plistlib
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

from release_identity import version_key


ROOT = Path(__file__).resolve().parents[1]
IDENTIFIER = "com.stanatny.bardesk.QuotaService"
BUNDLE = IDENTIFIER + ".xpc"
INFO = ROOT / "packaging/QuotaService-Info.plist"
PINS = ROOT / "packaging/quota-service.cdhash"
FIRST = "0.2.6-alpha.5"
SOURCES = ("QuotaRecords", "QuotaKeychain", "QuotaWire", "QuotaAPI", "QuotaChina", "QuotaGlobal")


def expected_hash(version):
    # 冻结记录只追加，不用新组件的哈希去校验历史版本。
    target = version_key("v" + version)
    if target < version_key("v" + FIRST):
        return None
    if PINS.is_symlink() or not PINS.is_file():
        raise ValueError("Missing quota service pin")
    selected = previous = None
    for line in PINS.read_text(encoding="ascii").splitlines():
        start, digest = line.split()
        key = version_key("v" + start)
        if (previous is None and start != FIRST) or (previous is not None and previous >= key):
            raise ValueError("Invalid quota service version order")
        if not re.fullmatch("[0-9a-f]{40}", digest):
            raise ValueError("Invalid quota service CDHash")
        if key <= target:
            selected = digest
        previous = key
    if not selected:
        raise ValueError("No matching quota service pin")
    return selected


def verify(bundle, pin=None, client=None):
    if bundle.is_symlink() or not bundle.is_dir():
        raise ValueError("Missing quota service or unexpected symlink")
    # 复用的封装只能包含这三份文件，不能夹带其他可执行文件、链接或私有数据。
    files = {"Contents/Info.plist", "Contents/MacOS/bardeskQuota", "Contents/_CodeSignature/CodeResources"}
    for path in bundle.rglob("*"):
        if path.is_symlink() or (not path.is_dir() and
                                 (not path.is_file() or str(path.relative_to(bundle)) not in files)):
            raise ValueError("Unexpected contents in quota service")
    if not os.access(bundle / "Contents/MacOS/bardeskQuota", os.X_OK):
        raise ValueError("Quota service is not executable")
    info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    # 仅已发行的首版组件使用独立会话。新组件需要宿主的图形安全会话显示系统授权。
    legacy = pin is not None and pin == expected_hash(FIRST)
    config = info.get("XPCService")
    expected = {"ServiceType": "Application"}
    if not legacy:
        expected["JoinExistingSession"] = True
    if config != expected or (not legacy and config["JoinExistingSession"] is not True):
        raise ValueError("Unexpected quota service session configuration")
    if (info.get("CFBundleIdentifier") != IDENTIFIER or info.get("CFBundleExecutable") != "bardeskQuota"
            or info.get("CFBundlePackageType") != "XPC!"
            or (client is not None and info.get("BardeskClientCertificate") != client)):
        raise ValueError("Unexpected quota service identity or client requirement")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", bundle], check=True)
    signature = subprocess.check_output(["/usr/bin/codesign", "-d", "--verbose=4", bundle],
                                        stderr=subprocess.STDOUT, text=True)
    match = re.search(r"^CDHash=([0-9a-f]{40})$", signature, re.M)
    if (not match or "Signature=adhoc" not in signature.splitlines()
            or "Identifier=" + IDENTIFIER not in signature.splitlines()
            or "Format=bundle with Mach-O thin (arm64)" not in signature.splitlines()
            or not re.search(r"^CodeDirectory .*\(adhoc,runtime\)", signature, re.M)):
        raise ValueError("Unexpected quota service signature, architecture or runtime")
    if pin is not None and match[1] != pin:
        raise ValueError("Quota service CDHash changed. Reuse the frozen bundle or explicitly review a service upgrade.")
    return match[1]


def build(bundle):
    macos = bundle / "Contents/MacOS"
    macos.mkdir(parents=True)
    shutil.copyfile(INFO, bundle / "Contents/Info.plist")
    subprocess.run(["swiftc", "-target", "arm64-apple-macos14.0", "-O", "-whole-module-optimization",
                    "-parse-as-library", "-module-name", "BardeskQuota",
                    *(f"Sources/bardesk/Quota/{name}.swift" for name in SOURCES),
                    "Sources/QuotaService/Service.swift", "-o", macos / "bardeskQuota"], cwd=ROOT, check=True)
    subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", "--options", "runtime", bundle], check=True)


def candidate(version):
    # 只生成待审核候选，绝不由构建脚本自动改写仓库内的冻结记录。
    cache = ROOT / ".local/quota-service"
    cache.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        bundle = Path(tmp) / BUNDLE
        build(bundle)
        digest = verify(bundle)
        frozen = cache / digest / BUNDLE
        if frozen.exists():
            verify(frozen, digest)
        else:
            frozen.parent.mkdir(exist_ok=True)
            bundle.rename(frozen)
        print(f"{version} {digest}" if version else digest)


def install(app):
    version = plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleShortVersionString"]
    # 打标签前本地预演会沿用上个版本号，也必须校验首个冻结版本。
    pin = expected_hash(version) or expected_hash(FIRST)
    destination = app / "Contents/XPCServices" / BUNDLE
    source = os.environ.get("BARDESK_QUOTA_SERVICE")
    if source is None:
        build(destination)
    else:
        bundle = Path(source)
        if not bundle.is_absolute() or bundle.name != BUNDLE:
            raise ValueError("BARDESK_QUOTA_SERVICE must be an absolute path to " + BUNDLE)
        verify(bundle, pin)
        shutil.copytree(bundle, destination, symlinks=True)
    print(verify(destination, pin))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--candidate", action="store_true")
    action.add_argument("--install", type=Path, metavar="APP")
    parser.add_argument("--for-version", metavar="VERSION", help="First version shipping this candidate")
    args = parser.parse_args()
    if args.candidate:
        if args.for_version:
            version_key("v" + args.for_version)
        candidate(args.for_version)
    else:
        if args.for_version:
            parser.error("--for-version requires --candidate")
        install(args.install.resolve())
