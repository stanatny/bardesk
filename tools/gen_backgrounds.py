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
    # v0.2.0 新增 5 套（2026-12-09，见 docs/二期规划与设计方案-v0.2.md §4.3）
    "solar-corona": "Total solar eclipse corona, molten orange and ember-red plasma filaments radiating around a dark disc "
                    "on the right side, deep charcoal-black space, glowing magnetic arcs, fine ash particles, cinematic, dark and moody",
    "cyber-night": "Distant rain-soaked cyberpunk city skyline at night, neon magenta, cyan and violet glows concentrated "
                   "on the right side, heavy black atmospheric haze, soft bokeh reflections, empty dark sky, minimal",
    # 这两套首版把亮部画在了画面中央（冰块 / 雾正落在文字区），改稿把亮部明确钉在最右侧 1/3
    "arctic-glacier": "View from deep inside a pitch-dark glacier ice cave toward a small distant opening of pale blue ice "
                      "on the far right edge, the left two-thirds of the frame is almost pure black ancient ice with only faint "
                      "dim teal veins, bright ice and cold light confined to the rightmost third, faint frost particles, serene and minimal",
    "amethyst-dust": "Amethyst crystal dust drifting through a dark violet nebula, lavender and deep purple starfield with fine "
                     "glittering particles, soft glow concentrated on the right, mostly black cosmic background",
    "jade-mist": "Jade green mist and dark mountain ridges confined to the right third of the frame, the left two-thirds is "
                 "nearly black empty night with only a very faint dark-green haze, emerald and teal fog glowing softly on the "
                 "far right, deep black-green shadows, ink-wash atmosphere, minimal and serene",
}

JOBS = [
    *(dict(theme=t, size=STRIP) for t in THEMES),
    # 宽屏：六款候选里 aurora / chrome / nebula 已有，v0.2.0 补齐其余三款与新增五套
    *(dict(theme=t, size=REGULAR) for t in THEMES),
]

# v0.2.0 新增主题的英文名与中文名（文档与来源记录共用）
NEW_THEME_LABELS = {
    "solar-corona": ("Solar Corona", "熔岩日冕"),
    "cyber-night": ("Cyber Night", "赛博霓虹夜"),
    "arctic-glacier": ("Arctic Glacier", "极地冰川"),
    "amethyst-dust": ("Amethyst Dust", "紫晶星尘"),
    "jade-mist": ("Jade Mist", "翡翠光雾"),
}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", help="comma-separated theme names to generate")
    parser.add_argument("--size", choices=("strip", "regular"), help="only generate this size (default: both)")
    parser.add_argument("--skip-existing", action="store_true",
                        help="skip a job whose output file already exists in the candidates folder")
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
        if args.size and job["size"] != (STRIP if args.size == "strip" else REGULAR):
            continue
        w, h = job["size"]
        prompt = f"{THEMES[job['theme']]}, {COMMON_STYLE}"
        out_path = OUT / f"{job['theme']}-{w}x{h}.png"
        if args.skip_existing and out_path.is_file():
            print(json.dumps({"ok": True, "skipped": True, "theme": job["theme"], "file": out_path.name}), flush=True)
            continue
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
