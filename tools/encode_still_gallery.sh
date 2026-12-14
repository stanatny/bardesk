#!/bin/bash
# 将本组 1672×941 的原始画稿编码为两种比例。长条屏的纵向裁切位置按画面主体单独确定。
set -euo pipefail
cd "$(dirname "$0")/.."
source_dir=${1:-.local/still-gallery/originals}
while read -r name top; do
  for format in strip regular; do
    if [[ "$format" == strip ]]; then
      height=480
      crop=(0 "$top" 1672 418)
    else
      height=1088
      crop=(6 0 1660 941)
    fi
    file="assets/backgrounds/$format/$name-1920x$height.webp"
    cwebp -quiet -q 91 -m 6 -crop "${crop[@]}" -resize 1920 "$height" "$source_dir/$name.png" -o "$file"
    cp "$file" Sources/bardesk/Resources/
  done
done <<'CROPS'
pine-inlet 280
red-canyon 250
quiet-lanes 276
blue-hour 226
tea-terraces 243
silk-dusk 235
tidal-sand 373
copper-ink 293
CROPS
