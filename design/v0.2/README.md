# bardesk v0.2.0 设计源文件

本目录存放 v0.2.0 新增组件、双皮肤 4×2 全量点亮视图与自定义布局/偏好设置的**可编辑 HTML/CSS/SVG 源文件**。渲染产物位于 `docs/assets/design/v0.2/`，供 `docs/二期规划与设计方案-v0.2.md` 和 `docs/执行计划-v0.2.md` 引用。

## 文件清单

| 源文件 | 对应导出图 | 尺寸 | 说明 |
| --- | --- | --- | --- |
| `dial-v2.js` | — | — | 皮肤 A「刻度台」共享 SVG 矢量组件库（含 12H 三针时钟与 5 个新增组件） |
| `matrix-v2.js` | — | — | 皮肤 B「点阵刻度」共享 SVG 矢量组件库（含点阵时钟与 5 个新增组件） |
| `01-skin-a-new-widgets.html` | `docs/assets/design/v0.2/01-skin-a-new-widgets.png` | `1920×560` | 皮肤 A 新增 5 组件特写（GPU / 电池 / 功耗与温度合并态 / 整机功耗独立态 / 温度与风扇独立态） |
| `02-skin-b-new-widgets.html` | `docs/assets/design/v0.2/02-skin-b-new-widgets.png` | `1920×560` | 皮肤 B 新增 5 组件特写（工业 LED 矩阵版） |
| `03-skin-a-regular-4x2.html` | `docs/assets/design/v0.2/03-skin-a-regular-4x2.png` | `1728×1117` | 皮肤 A 宽屏 4×2 全量点亮实景 |
| `04-skin-b-regular-4x2.html` | `docs/assets/design/v0.2/04-skin-b-regular-4x2.png` | `1728×1117` | 皮肤 B 宽屏 4×2 全量点亮实景 |
| `05-custom-layout-and-prefs.html` | `docs/assets/design/v0.2/05-custom-layout-and-prefs.png` | `1920×1120` | 自定义 6 列窄副屏实景 + 偏好设置（组件/尺寸停靠/动态背景/多语言）+ 菜单栏静默更新提示 |

## 重新渲染导出

在仓库根目录执行（需已安装 Google Chrome）：

```bash
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
for item in \
  "01-skin-a-new-widgets:1920,560" \
  "02-skin-b-new-widgets:1920,560" \
  "03-skin-a-regular-4x2:1728,1117" \
  "04-skin-b-regular-4x2:1728,1117" \
  "05-custom-layout-and-prefs:1920,1120"; do
  name="${item%%:*}"
  size="${item##*:}"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
    --force-device-scale-factor=1 --window-size="$size" --virtual-time-budget=2000 \
    --screenshot="docs/assets/design/v0.2/${name}.png" \
    "file://$(pwd)/design/v0.2/${name}.html"
done
```
