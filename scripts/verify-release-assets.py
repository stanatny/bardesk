#!/usr/bin/env python3
"""核对一份已回收的正式版或 Alpha 实包；不启动应用，不改动回收包或其签名。"""

import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
import quota_service
from release_identity import expected_identity


ROOT = Path(__file__).resolve().parents[1]


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def run(*arguments):
    result = subprocess.run(arguments, cwd=ROOT, capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}): {arguments!r}\n{result.stdout}{result.stderr}")
    return result.stdout + result.stderr


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def write_text_new(path, value):
    with path.open("x", encoding="utf-8") as destination:
        destination.write(value)


def write_json(path, value):
    write_text_new(path, json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2) + "\n")


def resource_manifest(app):
    # 可执行文件另做无签名比较；版本字段及签名是两份包允许存在差异的元数据。
    result = {}
    for path in sorted(app.rglob("*")):
        relative = path.relative_to(app)
        if "_CodeSignature" in relative.parts or str(relative) in {
            "Contents/Info.plist", "Contents/MacOS/bardesk", "Contents/CodeResources"
        }:
            continue
        if path.is_symlink():
            result[str(relative)] = {"type": "symlink", "target": os.readlink(path)}
        elif path.is_file():
            result[str(relative)] = {
                "type": "file", "bytes": path.stat().st_size, "sha256": sha256(path),
                "mode": oct(path.stat().st_mode & 0o777),
            }
    return result


def macho_evidence(executable):
    """保存逐 section 摘要；无签名整文件不同时，调用者可以定位代码或布局差异。"""
    data = executable.read_bytes()
    require(len(data) >= 32, "Mach-O header is truncated")
    header = struct.unpack_from("<IiiIIIII", data)
    require(header[0] == 0xFEEDFACF and header[1] == 0x0100000C, "Expected thin arm64 Mach-O")
    cursor = 32
    commands, sections = [], {}
    for _ in range(header[4]):
        require(cursor + 8 <= len(data), "Mach-O load command is truncated")
        command, size = struct.unpack_from("<II", data, cursor)
        require(size >= 8 and cursor + size <= len(data), "Invalid Mach-O load command size")
        blob = data[cursor:cursor + size]
        entry = {"command": hex(command), "bytes": size, "sha256": hashlib.sha256(blob).hexdigest()}
        if command == 0x1B:
            entry["uuid"] = blob[8:24].hex()
        commands.append(entry)
        if command == 0x19:
            require(size >= 72, "Mach-O segment command is truncated")
            count = struct.unpack_from("<I", blob, 64)[0]
            require(72 + count * 80 <= size, "Mach-O section table is truncated")
            for index in range(count):
                values = struct.unpack_from("<16s16sQQIIIIIIII", blob, 72 + index * 80)
                name = values[0].split(b"\0", 1)[0].decode()
                segment = values[1].split(b"\0", 1)[0].decode()
                length, offset, flags = values[3], values[4], values[8]
                value = {"bytes": length, "offset": offset, "flags": hex(flags)}
                if flags & 0xFF in {1, 0xC, 0x12}:
                    value["zeroFill"] = True
                else:
                    require(offset + length <= len(data), f"Section is outside file: {segment},{name}")
                    value["sha256"] = hashlib.sha256(data[offset:offset + length]).hexdigest()
                sections[f"{segment},{name}"] = value
        cursor += size
    return {"loadCommands": commands, "sections": sections}


def verify_signature(app, version):
    identity = expected_identity(version)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require("BardeskDevelopmentBuild" not in info, "Development bundle cannot be distributed")
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", str(app))
    signature = run("/usr/bin/codesign", "-dv", "--verbose=4", "-r-", str(app))
    lines = signature.splitlines()
    require("Identifier=com.stanatny.bardesk" in lines, "Unexpected signing identifier")
    if identity["signature"] == "adhoc":
        require("Signature=adhoc" in lines, "Expected historical ad-hoc signature")
    else:
        require("Signature=adhoc" not in lines, "Fixed-identity releases cannot be ad-hoc signed")
        with tempfile.TemporaryDirectory(dir=ROOT / ".local") as tmp:
            run("/usr/bin/codesign", "-d", f"--extract-certificates={tmp}/leaf-", str(app))
            require(sorted(p.name for p in Path(tmp).glob("leaf-*")) == ["leaf-0"],
                    "Expected a single self-signed release certificate")
            leaf = (Path(tmp) / "leaf-0").read_bytes()
        require(hashlib.sha256(leaf).hexdigest() == identity["certificateSHA256"],
                "Signing certificate differs from the pinned release certificate")
        # 发行证书自身是单证书链的根，系统默认要求使用 root。SHA-1 仅用于比对系统输出格式。
        fingerprint = hashlib.sha1(leaf, usedforsecurity=False).hexdigest()
        requirement = f'designated => identifier "com.stanatny.bardesk" and certificate root = H"{fingerprint}"'
        require(requirement in lines, "Unexpected designated requirement for the release certificate")
        pin = quota_service.expected_hash(version)
        if pin is not None:
            require(info.get("BardeskQuotaServiceHash") == pin, "Incorrect embedded quota service pin")
            services = app / "Contents/XPCServices"
            require(not services.is_symlink() and services.is_dir()
                    and [p.name for p in services.iterdir()] == [quota_service.BUNDLE],
                    "Missing or unexpected XPC service")
            identity["quotaServiceCDHash"] = quota_service.verify(services / quota_service.BUNDLE, pin, fingerprint)
    return identity, signature


def verify_app(app, version, revision):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    expected = {
        "CFBundleShortVersionString": version, "CFBundleVersion": version,
        "CFBundleIdentifier": "com.stanatny.bardesk", "BardeskSourceRevision": revision,
    }
    for key, value in expected.items():
        require(info.get(key) == value, f"{app.name}: {key}={info.get(key)!r}, expected {value!r}")
    require(info.get("CFBundleExecutable") == "bardesk", "Unexpected CFBundleExecutable")
    require(info.get("CFBundleIconFile") in {"AppIcon", "AppIcon.icns"}, "Unexpected CFBundleIconFile")
    identity, signature = verify_signature(app, version)
    executable = app / "Contents/MacOS/bardesk"
    architecture = run("lipo", "-archs", str(executable)).strip()
    require(architecture == "arm64", f"Unexpected architecture: {architecture}")
    icon = app / "Contents/Resources/AppIcon.icns"
    require(icon.is_file(), "Application icon is missing")
    whales = sorted((app / "Contents/Resources").rglob("ocean-whale.png"))
    require(bool(whales), "Whale texture is missing")
    for whale in whales:
        with whale.open("rb") as source:
            require(source.read(8) == b"\x89PNG\r\n\x1a\n", "Whale texture is not a PNG")
    metadata = {
        "version": version, "buildVersion": info["CFBundleVersion"], "revision": revision,
        "bundleID": info["CFBundleIdentifier"], "architecture": architecture,
        **identity, "executableSHA256": sha256(executable),
        "executableBytes": executable.stat().st_size, "iconSHA256": sha256(icon),
        "whaleTextures": {str(p.relative_to(app)): sha256(p) for p in whales},
    }
    return metadata, signature


def verify(args, out):
    version, revision = args.version, args.expected_revision[:8]
    require(re.fullmatch(r"[0-9a-f]{8,40}", args.expected_revision) is not None, "Expected revision must be 8–40 lowercase hex digits")
    require(re.fullmatch(r"(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-alpha\.(?:0|[1-9]\d*))?", version) is not None, "Expected MAJOR.MINOR.PATCH or MAJOR.MINOR.PATCH-alpha.N without v prefix")
    downloads = out / "download"
    names = [f"bardesk-{version}-macOS-arm64.{suffix}" for suffix in ("dmg", "zip")]
    expected_names = set(names + [name + ".sha256" for name in names])
    require(downloads.is_dir(), f"Missing download directory: {downloads}")
    require({p.name for p in downloads.iterdir()} == expected_names, "Download directory must contain exactly the four expected release assets")
    assets = {}
    for name in sorted(expected_names):
        file = downloads / name
        require(file.is_file() and not file.is_symlink(), f"Asset is not a regular file: {name}")
        assets[name] = {"sha256": sha256(file), "bytes": file.stat().st_size}
    for name in names:
        lines = (downloads / (name + ".sha256")).read_text().strip().splitlines()
        require(len(lines) == 1, f"Unexpected checksum file contents: {name}")
        match = re.fullmatch(r"([0-9a-fA-F]{64})\s+\*?(.+)", lines[0])
        require(match is not None and match[2] == name, f"Checksum must name the exact bare asset filename: {name}")
        require(match[1].lower() == assets[name]["sha256"], f"SHA256 mismatch: {name}")

    recovered = out / "recovered"
    require(not recovered.exists() or not any(recovered.iterdir()), "Recovered directory is not empty; use a fresh OUTDIR to preserve previous evidence/apps")
    recovered.mkdir()
    run("python3", str(ROOT / "scripts/verify-package-icons.py"), str(downloads / names[1]))
    run("ditto", "-x", "-k", str(downloads / names[1]), str(recovered))
    app = recovered / "bardesk.app"
    zip_metadata, zip_signing = verify_app(app, version, revision)
    write_text_new(out / "zip-codesign.txt", zip_signing)
    resources = resource_manifest(app)
    write_json(out / "resource-manifest.json", resources)

    mount = out / "mount"
    require(not os.path.ismount(mount), "Verification mountpoint is already mounted")
    mount.mkdir()
    require(not any(mount.iterdir()), "Verification mountpoint is not empty")
    try:
        run("hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", str(mount), str(downloads / names[0]))
        run("python3", str(ROOT / "scripts/verify-package-icons.py"), str(downloads / names[0]))
        dmg_app = mount / "bardesk.app"
        dmg_metadata, dmg_signing = verify_app(dmg_app, version, revision)
        write_text_new(out / "dmg-codesign.txt", dmg_signing)
        require(dmg_metadata == zip_metadata, "DMG and ZIP application metadata/executable differ")
        require(resource_manifest(dmg_app) == resources, "DMG and ZIP resource manifests differ")
        require((mount / "Applications").is_symlink() and os.readlink(mount / "Applications") == "/Applications", "DMG Applications link is missing or incorrect")
        require((mount / ".VolumeIcon.icns").is_file(), "DMG volume icon is missing")
    finally:
        if os.path.ismount(mount):
            run("hdiutil", "detach", str(mount))

    normalized = out / "normalized"
    normalized.mkdir()
    original = app / "Contents/MacOS/bardesk"
    unsigned = normalized / "bardesk-unsigned"
    shutil.copy2(original, unsigned)
    run("codesign", "--remove-signature", str(unsigned))
    require(sha256(original) == zip_metadata["executableSHA256"], "Recovered executable was unexpectedly modified")
    write_json(normalized / "macho-sections.json", macho_evidence(unsigned))
    for command, filename in ((("otool", "-l"), "load-commands.txt"), (("otool", "-hv"), "header.txt"), (("size", "-m"), "sizes.txt")):
        write_text_new(normalized / filename, run(*command, str(unsigned)))
    return {
        "success": True, "version": version, "expectedSourceCommit": args.expected_revision,
        "app": zip_metadata, "dmgApp": dmg_metadata, "assets": assets,
        "normalizedExecutable": {"path": "normalized/bardesk-unsigned", "bytes": unsigned.stat().st_size, "sha256": sha256(unsigned)},
        "resourceManifest": {"path": "resource-manifest.json", "entries": len(resources), "sha256": sha256(out / "resource-manifest.json")},
        "comparisonEvidence": {"sections": "normalized/macho-sections.json", "loadCommands": "normalized/load-commands.txt"},
        "checks": ["four exact release assets", "asset SHA256 and checksum filenames", "ZIP and DMG icon decoding", "version fields", "source revision", "bundle identifier", "strict " + zip_metadata["signature"] + " signature", "arm64", "whale texture", "Applications symlink", "DMG/ZIP signed executable and resource equality", "unsigned comparison copy; recovered app unchanged"],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", metavar="VERSION")
    parser.add_argument("outdir", metavar="OUTDIR", type=Path)
    parser.add_argument("expected_revision", metavar="EXPECTED_REVISION")
    args = parser.parse_args()
    out = args.outdir.expanduser().resolve()
    if not out.is_relative_to(ROOT / ".local"):
        parser.error("OUTDIR must be inside this repository's .local directory")
    if out.exists() and not out.is_dir():
        parser.error("OUTDIR must be a directory")
    out.mkdir(parents=True, exist_ok=True)
    # 目录只能预先包含下载资产；拒绝旧报告、旧输出和符号链接，不写失败报告覆盖旧证据。
    if any(path.name != "download" for path in out.iterdir()):
        parser.error("OUTDIR already contains verification evidence; use a fresh directory")
    downloads = out / "download"
    if downloads.is_symlink() or (downloads.exists() and not downloads.is_dir()):
        parser.error("download must be a normal directory, not a symbolic link")
    lock = out / ".verification-in-progress"
    try:
        write_text_new(lock, f"{args.version} {args.expected_revision}\n")
    except FileExistsError:
        parser.error("Another verification is using this OUTDIR; use a fresh directory")
    try:
        try:
            result = verify(args, out)
            write_json(out / "verification.json", result)
        except Exception as error:
            result = {"success": False, "version": args.version, "error": str(error)}
            try:
                write_json(out / "verification.json", result)
            except FileExistsError:
                # 即使其他进程意外写入同名报告，也不替换它。
                pass
            print(json.dumps(result, ensure_ascii=False), file=sys.stderr)
            return 1
        print(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2))
        return 0
    finally:
        lock.unlink(missing_ok=True)


if __name__ == "__main__":
    sys.exit(main())
