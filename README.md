# bardesk — 长条副屏监控桌面（macOS）

把主屏下方的 1920×480 长条副屏（ZeroMOD）变成可切换的监控桌面：CPU / 内存 / 磁盘 / 网络，可换桌面，带全局老板键。

**双皮肤与网络状态设计已确认，待 OpenCode 独立开发并附运行截图交付。** [本期定稿和验收要求](docs/视觉设计方案-v2.md)

第一版飞书文档（只读快照，含设计图）：https://bytedance.larkoffice.com/docx/JiaVdWcY2orRaaxD3EecEpIJnyd

设计图与背景候选见 `design/`；背景资产与生成脚本见 `assets/backgrounds/`、`tools/`。

许可：MIT（见 `LICENSE`）。

## 入口与阅读顺序

1. `docs/需求与交互设计.md` — 需求与交互设计（含适配档/内容缩放、默认置顶、两套布局、就地调整交互）
2. [本期视觉与技术方案](docs/视觉设计方案-v2.md)；[第一版设计方案](docs/视觉设计方案-v1.md)保留 E · Device 的历史说明和沿用规范
3. `docs/技术调研底稿.md` — 证据、方案对比、架构、风险、待验证项
4. `DECISIONS.md` — 生效决策台账
5. `OPEN_LOOPS.md` — 未决问题与行动项
6. `HANDOFF.md` — 当前交接快照

维护规则见 `AGENTS.md`。

## 开发

- 分支：`main` 稳定线，`dev` 开发线。
- 构建：`./scripts/make-app.sh`（Swift Package，release）→ `build/bardesk.app`。无需 Xcode，Command Line Tools 即可。
- 安装：`./scripts/install.sh` → `/Applications/bardesk.app` 并启动。
- 日志：`~/Library/Logs/bardesk/bardesk.log`（按 1 MB 轮转，保留 5 份）；菜单栏图标 → "打开日志文件"。
- 离屏渲染设计稿：`BARDESK_RENDER_PNG=/tmp/x.png ./build/bardesk.app/Contents/MacOS/bardesk`（`BARDESK_LAYOUT=regular` 渲染主屏布局）。
- 渲染约束见 `AGENTS.md` 与 `DECISIONS.md` D-020：不使用 SwiftUI `Canvas`。
