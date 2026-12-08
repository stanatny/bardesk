# bardesk 视觉候选

[双皮肤样式与可行性验证](skins/README.md)展示 B 的背景对照与网络状态样式。下表为第一轮选型的 HTML 设计稿。

在浏览器打开对应的 HTML 即可查看。四张图使用同一份演示场景：21:08、CPU 38%、内存 91/128 GB、上行 248 KB/s、下行不可用、磁盘占用 86%。图里的数值用于比较布局。本机网络实测记录在 [network-evidence.md](network-evidence.md)。

| 方案 | 紧凑 · 1920×480 | 常规 · 1728×1117 |
| --- | --- | --- |
| 刻度台 | [HTML](dial-compact.html) · [PNG](dial-compact.png) | [HTML](dial-regular.html) · [PNG](dial-regular.png) |
| 点阵刻度 | [HTML](matrix-compact.html) · [PNG](matrix-compact.png) | [HTML](matrix-regular.html) · [PNG](matrix-regular.png) |

刻度台的两种布局共用 `dial.js`、`dial.css`，并引用仓库 `assets/backgrounds/` 中的星云图。点阵刻度的样式和矢量图形内嵌在各自的 HTML 中。解压附件时保留目录结构。

在 macOS 仓库根目录可用无头 Chrome 重新导出，例如：

```sh
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --hide-scrollbars --force-device-scale-factor=1 \
  --window-size=1920,480 --virtual-time-budget=1000 \
  --screenshot="$PWD/design/codex/dial-compact.png" \
  "file://$PWD/design/codex/dial-compact.html"
```

导出常规版时将窗口设为 `1728,1117`，并替换输入、输出文件名。
