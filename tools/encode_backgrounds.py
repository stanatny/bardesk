#!/usr/bin/env python3
"""Encode generated backgrounds to WebP and install them into the app bundle resources.

Reads the PNG candidates written by tools/gen_backgrounds.py, crops the 1920x512 strips to
1920x480 (centered), encodes lossy WebP, checks fidelity against the PNG, writes
assets/backgrounds/{strip,regular}/<name>.webp, copies each file to Sources/bardesk/Resources/
and merges the provenance records into assets/backgrounds/sources.json.

Readability pass: when widgets are laid out across the full row, the last cell sits in the bottom-right
corner and its grey caption disappears if the plate is bright there (pale ice, neon, a corona). Plates whose
bottom-right corner is brighter than CORNER_MEAN_LIMIT get a smooth darkening falloff towards that corner.

Usage: uv run --with pillow python tools/encode_backgrounds.py --themes solar-corona,jade-mist [--quality 92] [--sizes strip,regular] [--check-only]
"""
from __future__ import annotations

import argparse
import json
import math
import shutil
from pathlib import Path

from PIL import Image, ImageChops, ImageStat

ROOT = Path(__file__).resolve().parent.parent
CANDIDATES = ROOT / "assets" / "backgrounds" / "candidates"
STRIP_OUT = ROOT / "assets" / "backgrounds" / "strip"
REGULAR_OUT = ROOT / "assets" / "backgrounds" / "regular"
RESOURCES = ROOT / "Sources" / "bardesk" / "Resources"
SOURCES = ROOT / "assets" / "backgrounds" / "sources.json"

STRIP_HEIGHT = 480
MIN_PSNR_DB = 41.0   # 低于该保真度则提高质量档重编（深色渐变最怕色带）
# 右下角（宽 1/6、高 3/8）的平均亮度上限：组件铺满整行时最后一格的注解落在这里
CORNER_MEAN_LIMIT = 42.0
# 压暗的过渡范围（相对宽高）：从这两个起点平滑过渡到右下角
CORNER_FADE_X = (0.55, 0.83)
CORNER_FADE_Y = (0.28, 0.60)


def smoothstep(value: float, start: float, end: float) -> float:
    t = min(1.0, max(0.0, (value - start) / (end - start)))
    return t * t * (3.0 - 2.0 * t)


def corner_mean(image: Image.Image) -> float:
    w, h = image.size
    return ImageStat.Stat(image.crop((int(w * 5 / 6), int(h * 5 / 8), w, h)).convert("L")).mean[0]


def dim_bottom_right(image: Image.Image) -> tuple[Image.Image, dict]:
    """右下角渐变压暗：核心区域乘以 factor，向左上平滑过渡到 1。"""
    before = corner_mean(image)
    factor = min(1.0, CORNER_MEAN_LIMIT / before) if before > 0 else 1.0
    if factor >= 1.0:
        return image, {"corner_mean_before": round(before, 1), "corner_mean_after": round(before, 1), "corner_factor": 1.0}
    w, h = image.size
    small_w, small_h = 96, 54
    mask = Image.new("L", (small_w, small_h))
    values = []
    for row in range(small_h):
        fy = smoothstep((row + 0.5) / small_h, *CORNER_FADE_Y)
        for column in range(small_w):
            fx = smoothstep((column + 0.5) / small_w, *CORNER_FADE_X)
            values.append(round(255 * (1 - (1 - factor) * fx * fy)))
    mask.putdata(values)
    mask = mask.resize((w, h), Image.BILINEAR)
    dimmed = ImageChops.multiply(image, Image.merge("RGB", (mask, mask, mask)))
    return dimmed, {"corner_mean_before": round(before, 1), "corner_mean_after": round(corner_mean(dimmed), 1),
                    "corner_factor": round(factor, 3)}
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
            image, corner_info = dim_bottom_right(image)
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
                "max_channel_delta": max_channel_delta(image, decoded), "bytes": size, "corner": corner_info,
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
