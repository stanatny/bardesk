"""实包验收与备用目录共用的签名策略。证书指纹只从受版本控制的公开文件读取。"""

import re
from pathlib import Path


PIN = Path(__file__).resolve().parents[1] / "packaging/release-cert.sha256"
VERSION = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-alpha\.(0|[1-9][0-9]*))?")


def version_key(tag, alpha=None):
    match = VERSION.fullmatch(tag)
    if not match:
        raise ValueError("Expected a vMAJOR.MINOR.PATCH[-alpha.N] tag")
    is_alpha = match[4] is not None
    if alpha is not None and is_alpha != alpha:
        raise ValueError("Release tag is in the wrong update channel")
    return tuple(int(match[i]) for i in (1, 2, 3)) + ((0, int(match[4])) if is_alpha else (1, 0))


def expected_identity(version):
    # 历史包不可重签。新包即使缺少指纹文件也绝不能退回临时签名。
    if version_key("v" + version) < version_key("v0.2.6-alpha.3"):
        return {"signature": "adhoc"}
    if PIN.is_symlink() or not PIN.is_file():
        raise ValueError("Missing release certificate fingerprint")
    digest = PIN.read_text(encoding="ascii")
    if not re.fullmatch(r"[0-9a-f]{64}\n?", digest):
        raise ValueError("Invalid SHA-256 fingerprint for the release certificate")
    return {"signature": "self-signed", "certificateSHA256": digest.rstrip("\n")}
