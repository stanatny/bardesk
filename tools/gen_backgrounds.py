#!/usr/bin/env python3
"""Generate bardesk background candidates via Hugging Face Inference Providers.

Token is read from ~/.cache/huggingface/token (never from argv or env echo).
Usage: uv run --with huggingface_hub --with pillow python tools/gen_backgrounds.py [--only theme]
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "backgrounds" / "candidates"
TOKEN_FILE = Path.home() / ".cache/huggingface/token"
MODEL = "Qwen/Qwen-Image-2512"

STRIP = (1920, 480)
REGULAR = (1920, 1088)

# 公共风格约束：深色、低对比、左 2/3 安静，避免与指标文字冲突
COMMON_STYLE = (
    "ultra-wide panoramic wallpaper, very dark overall, the left two-thirds kept calm, "
    "low-contrast and uncluttered so UI text can sit on it, fine film grain, no text, no logo, no watermark"
)
NEGATIVE = "text, letters, numbers, watermark, logo, people, faces, bright white areas, cluttered, oversaturated"

THEMES = {
    "aurora": "Flowing aurora ribbons in emerald, teal and violet over a deep navy-black sky, soft volumetric glow, "
              "a few drifting light particles, serene and premium, cinematic lighting",
    "synthwave": "Retro-futuristic synthwave horizon, glowing magenta and cyan wireframe grid receding into the distance, "
                 "subtle scanlines, dark purple-black sky, a thin bright horizon line",
    "chrome": "Abstract liquid chrome, flowing metallic ribbons with soft blue and violet reflections, sleek premium surfaces, "
              "smooth gradients, mostly dark negative space",
    "nebula": "Deep space nebula in indigo, cyan and faint magenta with scattered stars, dark and moody, soft volumetric clouds, "
              "astronomy photography style",
    "abyss": "Abyssal deep sea at night, glowing bioluminescent teal particles drifting like stars, navy-black water, "
             "ethereal light rays from above, serene",
    "datastream": "Faint holographic cyan and violet data streams and light streaks flowing horizontally across a black background, "
                  "futuristic HUD ambiance, subtle depth of field, minimal",
}

JOBS = [
    *(dict(theme=t, size=STRIP) for t in THEMES),
    dict(theme="aurora", size=REGULAR),
    dict(theme="chrome", size=REGULAR),
    dict(theme="nebula", size=REGULAR),
]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", help="comma-separated theme names to generate")
    args = parser.parse_args()
    only = {s.strip() for s in args.only.split(",")} if args.only else None

    if not TOKEN_FILE.is_file():
        print(json.dumps({"ok": False, "error": "token_file_missing", "path": str(TOKEN_FILE)}))
        return 2
    token = TOKEN_FILE.read_text().strip()

    from huggingface_hub import InferenceClient  # 延迟导入，脚本可先被静态检查
    from PIL import Image

    client = InferenceClient(model=MODEL, provider="auto", token=token)
    OUT.mkdir(parents=True, exist_ok=True)
    log_path = OUT / "sources.json"
    log = json.loads(log_path.read_text()) if log_path.exists() else {"model": MODEL, "items": []}
    results = []
    for job in JOBS:
        if only and job["theme"] not in only:
            continue
        w, h = job["size"]
        prompt = f"{THEMES[job['theme']]}, {COMMON_STYLE}"
        out_path = OUT / f"{job['theme']}-{w}x{h}.png"
        try:
            image = client.text_to_image(
                prompt=prompt,
                width=w,
                height=h,
                negative_prompt=NEGATIVE,
                num_inference_steps=30,
            )
            if not isinstance(image, Image.Image):
                print(json.dumps({"ok": False, "theme": job["theme"], "error": f"unexpected_type:{type(image).__name__}"}), file=sys.stderr)
                continue
            image = image.convert("RGB")
            image.save(out_path, optimize=True)
            entry = {
                "theme": job["theme"], "file": out_path.name, "width": image.width, "height": image.height,
                "prompt": prompt, "negative_prompt": NEGATIVE, "steps": 30,
                "generated_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
            }
            results.append(entry)
            log["items"] = [i for i in log["items"] if i.get("file") != out_path.name] + [entry]
            print(json.dumps({"ok": True, **{k: entry[k] for k in ("theme", "file", "width", "height")}}, ensure_ascii=False), flush=True)
        except Exception as error:  # 单张失败不中断整批
            print(json.dumps({"ok": False, "theme": job["theme"], "error": type(error).__name__, "detail": str(error)[:200]}), flush=True)
    log_path.write_text(json.dumps(log, ensure_ascii=False, indent=2) + "\n")
    return 0 if results else 1


if __name__ == "__main__":
    sys.exit(main())
