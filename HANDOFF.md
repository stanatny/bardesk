# HANDOFF.md — 当前交接快照

更新：2026-12-09（OpenCode@mini：v0.2.0 的 M1 完成，等单硕验收后进入 M2）

## 当前阶段

- **已发布基线**：`v0.1.2`（commit `460fe40`）已合入 `main` 与 `dev`，GitHub Releases 已交付 DMG/ZIP 与校验和。
- **当前活跃分支**：`feat/v0.2.0`，基于 `main` / `v0.1.2`。
- **v0.2.0 进度**：
  - **M1 已完成并推送**：插件引擎与按需采样、GPU / 电池 / 温度 / 功耗 / 风扇免 root 采集、双皮肤各 5 个新增组件、自定义画布与自由网格、中英即时切换。实际落地、验收证据、与计划的偏差、遗留项见 [M1 实现记录](docs/实现记录-v0.2-M1.md)。
  - **M2、M3 未开始。**
- **执行方**：OpenCode@mini（单硕 2026-12-09 指定）。

## 接手必读入口（按顺序）

1. `AGENTS.md`（项目规则、实测得出的开发约束、硬件采集约束、调试运行约定）
2. `docs/实现记录-v0.2-M1.md`（M1 实际做了什么、系统接口怎么用、哪些没验证）
3. `docs/执行计划-v0.2.md`（M2、M3 的任务清单与验收门禁；M1 已勾选）
4. `docs/二期规划与设计方案-v0.2.md` 与 `design/v0.2/`（M2 的偏好设置、轮播与更新提示设计在第 05 张）
5. `DECISIONS.md`（D-028 至 D-031）与 `OPEN_LOOPS.md`（T9–T13、Q20）

## 构建、测试、调试

- 构建：`swift build -c release && ./scripts/make-app.sh`。只装 Command Line Tools 也能构建；CLT 下会有两条链接器搜索路径提示，是工具链固有的。
- 测试：`./scripts/test.sh`。
- 调试运行与自截：必须带独立的 `BARDESK_DEFAULTS_SUITE` 和 `BARDESK_SCREEN`，并设 `BARDESK_EXIT_AFTER`，见 `AGENTS.md`「调试运行」。环境变量清单在 `Sources/bardesk/DebugOptions.swift` 顶部。
- 离屏渲染：`BARDESK_RENDER_PNG=/path.png` 配合 `BARDESK_PRESET` / `BARDESK_SKIN` / `BARDESK_SIZE` 等；布局排查可加 `BARDESK_DEBUG_LAYOUT=1` 打印网格与单元格尺寸。

## 主路线与交付约束

- 顺序不变：**M2（CA 60fps 动态引擎 + 可选 Metal / 视频 + 轮播 + 补齐宽屏与新增 5 套主题 + 纯 Swift GitHub Releases 静默更新器）→ M3（隐藏 / 锁屏 0fps 停帧 + 10 分钟性能压测 + 同步文档 + 打包预演）**。
- 纯 Swift（必要时含 `CBridge` 极简 C 桥接），零第三方运行时依赖。
- 性能预算：静态 5 组件 `≤ 0.6% CPU / ≤ 45 MB`；CA 60fps 动态 `≤ 1.0% CPU / ≤ 55 MB`；Metal 24fps 高特效 `≤ 2.5% CPU / ≤ 80 MB`。
- **发版红线**：里程碑完成的提交推送到 `feat/v0.2.0` 并在原飞书话题汇报；**严禁自行打 tag、自行发布 Release 或自行合并到 `main`**。

## 本机环境（仅本机参考）

- 工作目录：`~/Developer/GitHub/bardesk`；远端 `https://github.com/stanatny/bardesk`。
- 验证机是 Mac mini（Apple M6，32 GB，macOS 27.2.1），一块 1920×1080 @1x 屏，无内置电池；长条屏效果用自定义画布 1920×480 模拟。目标机 M4 Max 不在这台机器上。
- 工具链：Command Line Tools 与 Xcode 都装了，`xcode-select` 当前指向 Xcode。要验证纯 CLT 构建需加 `DEVELOPER_DIR=/Library/Developer/CommandLineTools`。
- HF token 位置不变；M2 主题出图脚本在 `tools/gen_backgrounds.py`。

## 默认下一步

1. 等单硕验收 M1（截图与性能数据已在原飞书话题）。
2. M2 开工前先做 T12：皮肤 B 的 6 格布局 CPU 偏高，把组件里的静态图层拆成可跳过的子视图，再叠加动态背景，否则 M3 的「CA 动态 + 6 组件 ≤ 1.0%」会很紧。
3. 按执行计划做 M2.1 动态背景与轮播 → M2.2 主题资产 → M2.3 静默更新器。

## 阻塞与待确认

- **T9**：笔记本电池读数（电量、充放电瓦数正负号、健康度、循环次数）和 M4 Max 的 SMC 键名没有实机验证，阻塞 M1 终验，需单硕在 M4 Max 上跑一次。
- **Q20**：表内微型注记（0 / 100、RPM、°C 等）现在是 11 px 下限，按设计稿实现；是否必须提到 14 px 待单硕决定。
