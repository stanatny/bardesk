#!/usr/bin/env python3
"""Post-process generated backgrounds: crop strips to 1920x480, organise folders, build a labelled contact sheet.

Usage: uv run --with pillow python tools/prepare_backgrounds.py

This is the v0.1.x PNG path for the first six candidates. Since v0.2.0 new themes go through
tools/encode_backgrounds.py instead (WebP, provenance merged into assets/backgrounds/sources.json),
so the bundled PNGs are not rewritten.
"""
from __future__ import annotations

import json
import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
CANDIDATES = ROOT / "assets" / "backgrounds" / "candidates"
STRIP_OUT = ROOT / "assets" / "backgrounds" / "strip"
REGULAR_OUT = ROOT / "assets" / "backgrounds" / "regular"
DESIGN_OUT = ROOT / "design" / "mockups" / "img"
SHEET = ROOT / "docs" / "assets" / "design" / "background-candidates.png"

LABELS = {
    "aurora": "1 Aurora / 极光",
    "synthwave": "2 Synthwave / 赛博网格",
    "chrome": "3 Chrome Flow / 液态金属",
    "nebula": "4 Nebula / 星云",
    "abyss": "5 Abyss / 深海荧光",
    "datastream": "6 Datastream / 数据流",
}


def font(size: int) -> ImageFont.ImageFont:
    for candidate in (
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/System/Library/Fonts/Helvetica.ttc",
    ):
        try:
            return ImageFont.truetype(candidate, size)
        except OSError:
            continue
    return ImageFont.load_default()


def main() -> None:
    for folder in (STRIP_OUT, REGULAR_OUT, DESIGN_OUT):
        folder.mkdir(parents=True, exist_ok=True)
    sources_path = CANDIDATES / "sources.json"
    sources = json.loads(sources_path.read_text()) if sources_path.exists() else {"items": []}

    strips: list[tuple[str, Image.Image]] = []
    order = {name.split(" ", 1)[1].split(" ")[0].lower(): i for i, name in enumerate(LABELS.values())}
    strip_paths = sorted(CANDIDATES.glob("*-1920x480.png"), key=lambda p: order.get(p.name.split("-")[0], 99))
    for path in strip_paths:
        theme = path.name.split("-")[0]
        image = Image.open(path).convert("RGB")
        if image.height != 480:  # 服务端把高度对齐到 64 的倍数，取中间 480
            top = (image.height - 480) // 2
            image = image.crop((0, top, 1920, top + 480))
        image.save(STRIP_OUT / path.name, optimize=True)
        shutil.copy2(STRIP_OUT / path.name, DESIGN_OUT / path.name)
        strips.append((theme, image))
        for item in sources["items"]:
            if item.get("file") == path.name:
                item["processed"] = {"file": f"strip/{path.name}", "width": 1920, "height": 480, "crop": "center"}

    for path in sorted(CANDIDATES.glob("*-1920x1088.png")):
        image = Image.open(path).convert("RGB")
        image.save(REGULAR_OUT / path.name, optimize=True)
        shutil.copy2(REGULAR_OUT / path.name, DESIGN_OUT / path.name)
        for item in sources["items"]:
            if item.get("file") == path.name:
                item["processed"] = {"file": f"regular/{path.name}", "width": image.width, "height": image.height}

    # 候选对比图：每条 1920x480 缩放到 1440 宽，左侧留编号标签
    if strips:
        scale = 1440 / 1920
        tile_w, tile_h, gap, label_w = 1440, int(480 * scale), 24, 360
        sheet = Image.new("RGB", (label_w + tile_w + gap * 2, gap + len(strips) * (tile_h + gap)), (12, 14, 20))
        draw = ImageDraw.Draw(sheet)
        f_label = font(27)
        for index, (theme, image) in enumerate(strips):
            tile = image.resize((tile_w, tile_h), Image.LANCZOS)
            y = gap + index * (tile_h + gap)
            draw.text((gap, y + tile_h // 2 - 18), LABELS.get(theme, theme), fill=(226, 232, 240), font=f_label)
            sheet.paste(tile, (label_w + gap, y))
            draw.rectangle((label_w + gap, y, label_w + gap + tile_w - 1, y + tile_h - 1), outline=(60, 66, 80), width=2)
        sheet.save(SHEET, optimize=True)
        print(json.dumps({"ok": True, "sheet": str(SHEET), "strips": len(strips), "size": sheet.size}))

    sources_path.write_text(json.dumps(sources, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"ok": True, "strip": [p.name for p in STRIP_OUT.glob("*.png")], "regular": [p.name for p in REGULAR_OUT.glob("*.png")]}))


if __name__ == "__main__":
    main()
