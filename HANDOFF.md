# HANDOFF.md — 当前交接快照

更新：2026-12-09（Antigravity@mini → OpenCode@mini 正式交接）

## 当前阶段

- **已发布基线**：`v0.1.2`（commit `460fe40`）已合入 `main` 与 `dev`，GitHub Releases 已交付 DMG/ZIP 与校验和（皮肤 A 12 小时三针 Core Animation 时钟 + 系统时间校准、皮肤 B 像素级对齐、64 位 IFMIB 实时网络流量与入站停滞自动回退、1920×480 实跑 0.48% CPU / 30 MB footprint）。
- **当前活跃分支**：`feat/v0.2.0`（已推送至 `origin/feat/v0.2.0`，包含 v0.2.0 完整设计稿、5 张高清设计板、可编辑 HTML/SVG 源文件与分阶段执行计划）。
- **当前接手方**：**OpenCode@mini**（已按单硕指令交接 v0.2.0 开发执行工作）。

## 接手必读入口（按顺序）

1. `AGENTS.md`（CLT 构建约束、禁用 SwiftUI `Canvas` 与逐格 `.shadow`、窗口 `lockFrame` 规则、日志与发版红线）
2. `docs/二期规划与设计方案-v0.2.md`（7 项需求设计稿、5 张设计图嵌入与本机实测数据）
3. `docs/执行计划-v0.2.md`（代码模块映射、80 字节 AppleSMC C 结构体等底层踩坑要点、M1 → M2 → M3 任务清单与验收门禁）
4. `design/v0.2/` 与 `docs/assets/design/v0.2/01–05.png`（双皮肤新增 5 组件与自定义布局/偏好设置的精确像素蓝图）
5. `DECISIONS.md`（见 `D-028`）与 `OPEN_LOOPS.md`（见 `T9–T11`）

## 主路线与交付约束

- 严格按 **M1（插件引擎 + 新传感器 + 双皮肤 5 新增组件 + 自定义画布与自由网格 + 中英即时切换）→ M2（CA 60fps 默认动态引擎 + 可选 Metal/视频 + 轮播 + 12 套主题 + 纯 Swift GitHub Releases 静默更新器）→ M3（休眠 0fps 停帧 + 10 分钟性能压测 + 同步文档 + 打包预演）** 顺序推进。
- 纯 Swift（SwiftUI 形状/Path + AppKit + Core Animation，必要时配极简 C SMC 桥接 target），Command Line Tools 可直接 `swift build -c release` 与 `./scripts/make-app.sh`，零第三方运行时依赖。
- 性能硬预算：静态 5 组件 `≤ 0.6% CPU / ≤ 45 MB`；CA 60fps 轻量动态 `≤ 1.0% CPU / ≤ 55 MB`；Metal 24fps 高特效 `≤ 2.5% CPU / ≤ 80 MB`。
- **发版红线**：所有开发提交推送至 `feat/v0.2.0`，每完成一个里程碑在当前飞书话题附真实应用截图与性能数据汇报；**严禁自行打 tag、自行发布 Release 或自行合并到 `main`**。

## 本机环境（仅本机参考）

- 工作目录：`~/Developer/GitHub/bardesk`（同机可直接 `cd ~/Developer/GitHub/bardesk && git status`）
- 远端仓库：`https://github.com/stanatny/bardesk`（分支 `feat/v0.2.0`）
- 测试机（Mac mini，macOS 27.2.1）：已验证免 root 读取 GPU（`IOAccelerator`）、SoC 温度（`IOHIDEventSystem` 43 路 + `AppleSMC Tp09`）、整机功耗/风扇（`AppleSMC PSTR`/`F0Ac`）、CA 60fps（0.27% CPU / 9.7 MB）与 Metal 24fps（1.85% CPU / 36–48 MB）；无内置电池，电池与 M4 Max SMC 键名需待用户真机复测（T9）。
- HF PRO token 已就位（`~/.cache/huggingface/token`）；M2 主题出图脚本位于 `tools/gen_backgrounds.py`。

## 默认下一步（OpenCode 立即启动）

1. 在 `~/Developer/GitHub/bardesk` 核对已在 `feat/v0.2.0` 最新提交并阅读 `docs/执行计划-v0.2.md`；
2. 启动 **M1**（`WidgetRegistry` / `MetricProvider` → GPU/电池/功耗/温度采集器 → 双皮肤 5 组件 → 自定义画布与自由网格 → `L10n` 中英文即时切换）；
3. M1 编译验收、自截双皮肤与偏好设置截图、记录稳态性能后，推送 `feat/v0.2.0` 并在原飞书话题向单硕汇报。

## 阻塞项

无技术硬阻塞；仅 T9（M4 Max 电池与 SMC 键名复核）需在 M1 完成后由单硕在 M4 Max 实机确认。
