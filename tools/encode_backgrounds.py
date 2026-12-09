#!/usr/bin/env python3
"""Encode generated backgrounds to WebP and install them into the app bundle resources.

Reads the PNG candidates written by tools/gen_backgrounds.py, crops the 1920x512 strips to
1920x480 (centered), encodes lossy WebP, checks fidelity against the PNG, writes
assets/backgrounds/{strip,regular}/<name>.webp, copies each file to Sources/bardesk/Resources/
and merges the provenance records into assets/backgrounds/sources.json.

Usage: uv run --with pillow python tools/encode_backgrounds.py --themes solar-corona,jade-mist [--quality 92] [--sizes strip,regular] [--check-only]
"""
from __future__ import annotations

import argparse
import json
import math
import shutil
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
CANDIDATES = ROOT / "assets" / "backgrounds" / "candidates"
STRIP_OUT = ROOT / "assets" / "backgrounds" / "strip"
REGULAR_OUT = ROOT / "assets" / "backgrounds" / "regular"
RESOURCES = ROOT / "Sources" / "bardesk" / "Resources"
SOURCES = ROOT / "assets" / "backgrounds" / "sources.json"

STRIP_HEIGHT = 480
MIN_PSNR_DB = 41.0   # 低于该保真度则提高质量档重编（深色渐变最怕色带）
CHUNK = 1 << 20


def psnr(a: Image.Image, b: Image.Image) -> float:
    """RGB 三通道合计的峰值信噪比（dB）"""
    pa, pb = a.tobytes(), b.tobytes()
    squared = 0
    for i in range(0, len(pa), CHUNK):
        squared += sum((x - y) * (x - y) for x, y in zip(pa[i:i + CHUNK], pb[i:i + CHUNK]))
    mse = squared / len(pa)
    return math.inf if mse == 0 else 10.0 * math.log10(255.0 * 255.0 / mse)


def max_channel_delta(a: Image.Image, b: Image.Image) -> int:
    pa, pb = a.tobytes(), b.tobytes()
    worst = 0
    for i in range(0, len(pa), CHUNK):
        worst = max(worst, max(abs(x - y) for x, y in zip(pa[i:i + CHUNK], pb[i:i + CHUNK])))
    return worst


def encode(image: Image.Image, quality: int, path: Path) -> tuple[Image.Image, float]:
    image.save(path, "WEBP", quality=quality, method=6)
    decoded = Image.open(path).convert("RGB")
    return decoded, psnr(image, decoded)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--themes", required=True, help="comma-separated theme names to encode")
    parser.add_argument("--sizes", default="strip,regular", help="comma-separated sizes to encode (default: strip,regular)")
    parser.add_argument("--quality", type=int, default=92, help="WebP quality (default 92)")
    parser.add_argument("--check-only", action="store_true", help="report fidelity without writing files")
    args = parser.parse_args()
    themes = {t.strip() for t in args.themes.split(",") if t.strip()}
    sizes = {s.strip() for s in args.sizes.split(",") if s.strip()}

    candidate_log = CANDIDATES / "sources.json"
    generated = json.loads(candidate_log.read_text()) if candidate_log.exists() else {"items": []}
    records = {item["file"]: item for item in generated["items"]}
    sources = json.loads(SOURCES.read_text()) if SOURCES.exists() else {"model": generated.get("model", "Qwen/Qwen-Image-2512"), "items": []}

    total_bytes = 0
    for kind, height, out_dir in (("strip", STRIP_HEIGHT, STRIP_OUT), ("regular", 1088, REGULAR_OUT)):
        if kind not in sizes:
            continue
        for theme in sorted(themes):
            png = CANDIDATES / f"{theme}-1920x{height}.png"
            if not png.is_file():
                print(json.dumps({"ok": False, "theme": theme, "error": f"candidate missing: {png.name}"}))
                continue
            image = Image.open(png).convert("RGB")
            crop = "none"
            if kind == "strip" and image.height != STRIP_HEIGHT:
                top = (image.height - STRIP_HEIGHT) // 2
                image = image.crop((0, top, image.width, top + STRIP_HEIGHT))
                crop = "center"
            webp_name = f"{theme}-1920x{height}.webp"
            target = out_dir / webp_name
            quality = args.quality
            if args.check_only:
                out_dir.mkdir(parents=True, exist_ok=True)
                decoded, db = encode(image, quality, out_dir / f".check-{webp_name}")
                (out_dir / f".check-{webp_name}").unlink(missing_ok=True)
                size = 0
            else:
                out_dir.mkdir(parents=True, exist_ok=True)
                decoded, db = encode(image, quality, target)
                if db < MIN_PSNR_DB:
                    quality = min(100, quality + 5)
                    decoded, db = encode(image, quality, target)
                shutil.copy2(target, RESOURCES / webp_name)
                size = target.stat().st_size
                total_bytes += size
            processed = {
                "file": f"{kind}/{webp_name}", "width": image.width, "height": image.height,
                "crop": crop, "format": "webp", "quality": quality, "psnr_db": round(db, 1),
                "max_channel_delta": max_channel_delta(image, decoded), "bytes": size,
            }
            print(json.dumps({"ok": True, "theme": theme, **processed}))
            if args.check_only:
                continue
            record = records.get(png.name, {})
            sources["items"] = [i for i in sources["items"] if i.get("file") != png.name]
            sources["items"].append({
                "theme": theme, "file": png.name, "width": record.get("width", image.width),
                "height": record.get("height", height), "prompt": record.get("prompt", ""),
                "negative_prompt": record.get("negative_prompt", ""), "steps": record.get("steps", 30),
                "generated_at": record.get("generated_at", ""), "processed": processed,
            })

    if not args.check_only:
        SOURCES.write_text(json.dumps(sources, ensure_ascii=False, indent=2) + "\n")
        print(json.dumps({"ok": True, "sources": str(SOURCES.relative_to(ROOT)), "items": len(sources["items"]), "total_bytes": total_bytes}))


if __name__ == "__main__":
    main()
