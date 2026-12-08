#!/usr/bin/env python3
"""Generate bardesk app-icon candidates via Hugging Face Inference Providers.

Token is read from ~/.cache/huggingface/token. Artwork is generated full-bleed at 1024x1024,
then masked into the macOS squircle and composed on a transparent 1024 canvas.

Usage: uv run --with huggingface_hub --with pillow python tools/gen_icons.py [--only name]
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "design" / "icons"
RAW = OUT / "raw"
TOKEN_FILE = Path.home() / ".cache/huggingface/token"
MODEL = "black-forest-labs/FLUX.1-dev"

COMMON = (
    "macOS app icon artwork, full-bleed square, centered, dark navy-to-black gradient background with a faint nebula glow "
    "in teal and violet, glossy glass, soft neon light, premium Apple design language, minimal and clean, lots of negative space, "
    "at most three simple glowing elements, no text, no letters, no logo, no watermark. "
    "Product context: the app turns a secondary ultra-wide monitor into a personalized system dashboard "
    "(CPU, memory, network and disk gauges over a themed wallpaper) that stays pinned on top of the desktop."
)

CANDIDATES = {
    # 一台超宽屏 + 三个抽象仪表元素（格子 / 双条 / 波形）
    "screen": "A slim ultra-wide monitor seen straight from the front with a thin luminous teal frame; its screen shows a "
              "very simplified dashboard: a small 2x2 grid of glowing teal squares on the left, two short rounded bars "
              "(violet and amber) in the middle, and one thin cyan waveform line on the right; floating with a soft reflection underneath",
    # 分层：屏 + 悬浮玻璃面板（置顶覆盖的隐喻）
    "layer": "A minimalist screen shape with a glowing translucent dark-glass panel hovering slightly above it; the panel holds "
             "three tiny elements: a teal square grid, a violet bar and an amber dot; thin light rim, strong sense of layering",
    # 个性化壁纸：屏内星空 + 一个弧形表 + 两根小条
    "wall":  "An ultra-wide screen silhouette filled with a tiny starfield and a single elegant teal arc gauge, with two small "
             "glowing bars (violet, amber) beside it; thin luminous frame, calm and minimal",
    # 极简：深色玻璃方块 + 一根分三段变色的光条（保留 3 号气质 + 产品三色）
    "tribar": "A dark glass rounded square with a single horizontal glowing bar in the center, the bar split into three segments "
              "colored teal, violet and amber of different lengths, thin luminous rim; iconic, readable at small sizes",
}

def squircle_mask(size: int, exponent: float = 4.8) -> "Image.Image":
    from PIL import Image
    mask = Image.new("L", (size, size), 0)
    px = mask.load()
    half = size / 2.0
    for y in range(size):
        ny = (y + 0.5 - half) / half
        for x in range(size):
            nx = (x + 0.5 - half) / half
            if abs(nx) ** exponent + abs(ny) ** exponent <= 1:
                px[x, y] = 255
    return mask


def compose(art: "Image.Image", canvas: int = 1024, inset: int = 824) -> "Image.Image":
    """Place the masked artwork on a transparent canvas with Apple-like margins and a soft shadow."""
    from PIL import Image, ImageFilter
    art = art.convert("RGB").resize((inset, inset), Image.LANCZOS)
    mask = squircle_mask(inset)
    icon = Image.new("RGBA", (inset, inset), (0, 0, 0, 0))
    icon.paste(art, (0, 0), mask)

    out = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    offset = (canvas - inset) // 2
    shadow = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    shadow.paste(Image.new("RGBA", (inset, inset), (0, 0, 0, 110)), (offset, offset + 10), mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    out.alpha_composite(shadow)
    out.alpha_composite(icon, (offset, offset))
    return out


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", help="comma-separated candidate names")
    args = parser.parse_args()
    only = {s.strip() for s in args.only.split(",")} if args.only else None

    if not TOKEN_FILE.is_file():
        print(json.dumps({"ok": False, "error": "token_file_missing"}))
        return 2
    token = TOKEN_FILE.read_text().strip()
    from huggingface_hub import InferenceClient
    from PIL import Image

    RAW.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    client = InferenceClient(model=MODEL, provider="auto", token=token)
    log_path = OUT / "sources.json"
    log = json.loads(log_path.read_text()) if log_path.exists() else {"model": MODEL, "items": []}

    for name, motif in CANDIDATES.items():
        if only and name not in only:
            continue
        raw_path = RAW / f"{name}-1024.png"
        final_path = OUT / f"{name}-icon-1024.png"
        prompt = f"{motif}. {COMMON}"
        try:
            image = client.text_to_image(prompt=prompt, width=1024, height=1024, num_inference_steps=40,
                                         negative_prompt="text, letters, words, watermark, logo, signature, people")
            image = image.convert("RGB")
            image.save(raw_path, optimize=True)
            compose(image).save(final_path, optimize=True)
            log["items"] = [i for i in log["items"] if i.get("name") != name] + [{
                "name": name, "file": final_path.name, "prompt": prompt,
                "generated_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")}]
            print(json.dumps({"ok": True, "name": name, "file": final_path.name}), flush=True)
        except Exception as error:
            print(json.dumps({"ok": False, "name": name, "error": type(error).__name__, "detail": str(error)[:200]}), flush=True)
    log_path.write_text(json.dumps(log, ensure_ascii=False, indent=2) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
