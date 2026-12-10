# HANDOFF.md — 当前交接快照

更新：2026-12-10（OpenCode@mini：v0.2.0 的 M2 完成并按设计稿对齐，等单硕验收后进入 M3）

## 当前阶段

- **已发布基线**：`v0.1.2`（commit `460fe40`）已合入 `main` 与 `dev`，GitHub Releases 已交付 DMG/ZIP 与校验和。
- **当前活跃分支**：`feat/v0.2.0`，基于 `main` / `v0.1.2`。
- **v0.2.0 进度**：
  - **M1 已完成并推送**：插件引擎与按需采样、GPU / 电池 / 温度 / 功耗 / 风扇免 root 采集、双皮肤各 5 个新增组件、自定义画布与自由网格、中英即时切换。见 [M1 实现记录](docs/实现记录-v0.2-M1.md)。
  - **M2 已完成并推送**：背景三档（静态 / 轻量动态 / 着色器 / 视频）与自动降级、定时轮播与交叉淡化、补齐三套宽屏图并新增五套主题（共 12 套）、纯 Swift 的 GitHub Releases 静默更新器。见 [M2 实现记录](docs/实现记录-v0.2-M2.md)。
  - **按设计稿对齐已完成并推送**（M2 记录第 11 节，规则记在 D-036）：顶栏与页首标签（组件标题旁的小标签按单硕意见全部去掉）、6 列窄屏的短标题与短注解、偏好页并回三个页签、自定义图片背景、菜单三项改名、主题图右下角压暗。`v0.2.0-alpha.1` 不含这一批。
  - **复核后的修正已完成并推送**（M2 记录第 12 节）：菜单「检查更新…」行尾的「自动 / 手动」、皮肤 B 长条屏时钟格的 24 小时标尺、更新器在断网时不擦掉已检出的更新提示。温控改名（Q27）与着色器档去掉光带（Q28）也已按单硕的决定做完并推送（M2 记录第 14 节，D-037）。
  - **`v0.2.0-alpha.2` 已发布**（2026-12-10，tag `9138747`，Pre-release，Release 页面英文）：设计稿对齐、复核修正、小标签去掉、温控改名、着色器档去掉光带。见 M2 记录第 15 节。
  - **M3 未开始。**
- **执行方**：OpenCode@mini（单硕 2026-12-09 指定）。

## 接手必读入口（按顺序）

1. `AGENTS.md`（项目规则、实测得出的开发约束、硬件采集约束、背景引擎与静默更新、调试运行约定）
2. `docs/实现记录-v0.2-M1.md`、`docs/实现记录-v0.2-M2.md`（实际做了什么、系统接口怎么用、哪些没验证）
3. `docs/执行计划-v0.2.md`（M3 的任务清单与验收门禁；M1、M2 已勾选）
4. `docs/二期规划与设计方案-v0.2.md` 与 `design/v0.2/`（M3 涉及的休眠节能与交付复核）
5. `DECISIONS.md`（D-028 至 D-037）与 `OPEN_LOOPS.md`（T9–T17、Q20–Q28）

## 构建、测试、调试

- 构建：`swift build -c release && ./scripts/make-app.sh`。只装 Command Line Tools 也能构建；CLT 下会有两条链接器搜索路径提示，是工具链固有的。版本号取当前提交的 tag，没有 tag 就沿用最近一个 tag 的（分支最新提交打出来是 `0.2.0-alpha.1`）。
- 测试：`./scripts/test.sh`。
- 调试运行与自截：必须带独立的 `BARDESK_DEFAULTS_SUITE` 和 `BARDESK_SCREEN`，并设 `BARDESK_EXIT_AFTER`，见 `AGENTS.md`「调试运行」。环境变量清单在 `Sources/bardesk/DebugOptions.swift` 顶部。
- 动效画面只能靠真实窗口自截核对：离屏渲染（`BARDESK_RENDER_PNG`）不画 AppKit 视图，三档动效在离屏图里都是静态的。
- 更新流程演练：`./scripts/update-drill.sh`，核对 `python3 scripts/verify-update-drill.py build/update-drill`。先跑 `./scripts/make-app.sh`。

## 主路线与交付约束

- 剩下 **M3（隐藏 / 锁屏停帧的端到端验证 + 10 分钟全场景性能压测 + 同步文档 + 打包预演）**。
- 纯 Swift（含 `CBridge` 极简 C 桥接），零第三方运行时依赖。
- 性能预算：静态 5 组件 `≤ 0.6% CPU / ≤ 45 MB`；CA 60fps 动态 `≤ 1.0% CPU / ≤ 55 MB`；Metal 24fps 高特效 `≤ 2.5% CPU / ≤ 80 MB`。M2 实测分别为 0.42%–0.48% / 26 MB、0.32%–0.52% / 23–26 MB、2.0%–2.2% / 47–48 MB。
- **发版红线**：里程碑完成的提交推送到 `feat/v0.2.0` 并在原飞书话题汇报；**严禁自行打 tag、自行发布 Release 或自行合并到 `main`**。

## 本机环境（仅本机参考）

- 工作目录：`~/Developer/GitHub/bardesk`；远端 `https://github.com/stanatny/bardesk`。
- 验证机是 Mac mini（Apple M6，32 GB，macOS 27.2.1），一块 1920×1080 @1x 屏，无内置电池；长条屏效果用自定义画布 1920×480 模拟。目标机 M4 Max 不在这台机器上。
- 工具链：Command Line Tools 与 Xcode 都装了，`xcode-select` 当前指向 Xcode。要验证纯 CLT 构建需加 `DEVELOPER_DIR=/Library/Developer/CommandLineTools`。
- HF token 位置不变；出图脚本 `tools/gen_backgrounds.py`，WebP 编码入库 `tools/encode_backgrounds.py`。

## 默认下一步

1. 等单硕验收 `v0.2.0-alpha.2`（2026-12-10 发布，内容见 M2 记录第 15 节），并确认 T9、Q20–Q24。分区温控改名后，T9 在 M4 Max 上要一并看三个集群的键是否读得到。Alpha 的反馈如有问题，按 `docs/RELEASING.md` 第 1.1 节发下一个序号。
2. 按执行计划做 M3：隐藏 / 锁屏 / 睡眠时停帧的端到端验证、10 分钟全场景压测、同步文档、本地打包预演，停在 `feat/v0.2.0`。
3. M3 压测时一并看 T12（皮肤 B 6 格的 CPU）和 T15（WindowServer 与 GPU 口径）。

## 阻塞与待确认

- **T9**：笔记本电池读数（电量、充放电瓦数正负号、健康度、循环次数）和 M4 Max 的 SMC 键名没有实机验证，阻塞 M1 终验，需单硕在 M4 Max 上跑一次。
- **Q20**：表内微型注记（0 / 100、RPM、°C 等）现在是 11 px 下限，按设计稿实现；是否必须提到 14 px 待单硕决定。
- **Q21**：应用内更新依赖 HTTPS 与 GitHub 账号安全（ad-hoc 签名）；是否接受，或改成 Developer ID 签名加公证。
- **Q22**：更新安装后自动去掉新版的下载隔离标记；是否保留。
- **Q23**：组件铺满整行时，部分主题右下角的灰色小字偏弱；是否加强右侧遮罩。
- **Q24**：设计稿的出入已按单硕的要求改完，等验收。
- **Q25**（已关闭）：页面上只保留版本号；小标签（「新增 / v0.2 NEW」「合并 / 独立」「未启用」）全部去掉。
- **Q26**（已确认）：未打 tag 的构建沿用最近一个 tag 的版本号。
- **T17**：性能的绝对值复测放到 M3 压测（单硕 12-10：性能后面再做压测）。
- **Q27**（已关闭）：分区温控已按 AppleSMC 的集群键改名，缺键时整组回退；M4 Max 上随 T9 复测。
- **Q28**（已关闭）：着色器档不再叠轻量光带。
- **工作流改动待推送**：`.github/workflows/release.yml` 里「预发布自动标记」与「手动触发只构建」已经写好但没生效，本机的 GitHub 令牌缺 `workflow` 权限。在本机执行 `gh auth refresh -h github.com -s workflow` 补权限后推送。**在此之前不要手动触发发版工作流**，旧的流程会直接建 Release；预发布的 Release 建好后要用 `gh release edit <tag> --prerelease` 手动标记。
