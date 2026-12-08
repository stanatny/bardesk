# AGENTS.md — bardesk 项目规则

## 项目定位

macOS 常驻应用，面向 1920×480 长条副屏（ZeroMOD）。目标平台仅 macOS，目标机器首先是用户的 M4 Max。产品语言与交互以 `docs/需求与交互设计.md` 为准，本期双皮肤、背景选择和网络格以 `docs/视觉设计方案-v2.md` 为准，沿用的视觉规范见 `docs/视觉设计方案-v1.md`，技术事实见 `docs/技术调研底稿.md`。飞书文档只是只读快照，冲突时以仓库为准。

## 阅读顺序

`README.md` → `docs/需求与交互设计.md` → `docs/视觉设计方案-v2.md` → `docs/视觉设计方案-v1.md` → `docs/技术调研底稿.md` → `DECISIONS.md` → `OPEN_LOOPS.md` → `HANDOFF.md`。

## 工作规则

- 需求与交互设计冻结为 v1.0 之前，不写产品代码；允许写技术验证用的小型测试程序（列入 OPEN_LOOPS 的 T 项）。
- 新信息先做影响分析：只有改变目标用户、体验、可行性、范围或风险时才更新决策与方案；否则只沉淀证据。
- 决策变化更新 `DECISIONS.md`，问题开闭更新 `OPEN_LOOPS.md`，阶段/路线/默认下一步变化更新 `HANDOFF.md`。旧决策标"已替代"并保留，不删除。
- 区分：已证实事实 / 直接推断 / 工作假设 / 生效决策 / Demo 临时方案 / 正式化要求 / 已替代路线 / 待验证问题。
- 面向用户的决策稿定稿前运行 `humanizer-zh`，并用 exploring-product-directions 的 `check_decision_doc.py` 检查。
- 代码注释中文，日志与错误信息英文，格式化遵循 Swift 官方工具（swift-format / swiftlint）。完成开发后不自动提交，等待用户 review。
- 不把凭据、个人绝对路径写入将公开的仓库文档；本机路径只出现在 HANDOFF 的"本机环境"小节。

## 仓库

- 个人 GitHub：`stanatny`；工作目录 `~/Developer/GitHub/bardesk`。
- 可见性 public 已由用户授权（2026-12-08）；仓名待用户确认后创建远端。

## 文档与资产位置

- `docs/` 只放文档，文件名不带编号；文档引用的图片统一放 `docs/assets/<主题>/`，用相对路径引用。
- `design/` 放可编辑的设计源文件（HTML/CSS）；渲染产物需要被文档引用时，输出到 `docs/assets/design/`。
- `assets/backgrounds/` 放生成的背景图与 `sources.json`；`tools/` 放可复现的生成脚本。

## 开发约束（实测得出）

- 只用 Command Line Tools 也能构建：不要引入 xcodeproj、XcodeGen 或只在 Xcode 可用的能力；`@State` 宏在 CLT SDK 下不可编译，用 `@StateObject` / `ObservableObject`。
- 不使用 SwiftUI `Canvas`（每个实例分配 ~270 MB GPU 堆）与逐格 `.shadow`；用形状绘制，阴影只加在整块一层。
- 持续位移动画（如网络光点）用 Core Animation 图层动画（`CABasicAnimation` 无限循环），不要用 `TimelineView`（每帧重绘整棵子树）或 SwiftUI 隐式动画驱动位置（实测 CPU 17%）；CA 方案 CPU 与静态持平。
- `NSHostingView` 直接做 contentView 并设置 `autoresizingMask = [.width, .height]`；窗口尺寸用 `lockFrame` 锁定为目标屏；禁止手动设置 `contentView.frame`（窗口内坐标，设错会全黑）和 `sizingOptions = []`（宿主不布局）。调试渲染用 `BARDESK_SELF_CAPTURE=/path.png` 自截窗口。
- 性能预算以 `footprint -p <pid>` 与 `top -l 4 -s 2 -pid <pid>` 稳态为准：footprint ≤ 80 MB、空闲 CPU ≤ 1%。

## 日志与诊断

- 运行日志用 `Log.info/warn/error` 写入 `~/Library/Logs/bardesk/bardesk.log`（英文，结构化：事件 + 屏幕列表 + 原因）。关键事件必记：启动、绑定/重绑、窗口显示/隐藏及原因、热键、选屏、采样失败。
- 排查显示问题先用日志，再用 `BARDESK_SELF_CAPTURE=/path.png <app二进制>` 自截窗口拿真实像素。
- 屏幕列表可能瞬时不完整：判定"屏幕被移除"必须经过 1.5 秒宽限；同一块屏不得重复贴附 / 置顶（会造成闪烁）。

## 网络计数注意事项

- v2 网络格按系统路径展示连接状态。以下是 v1 速率组件的历史限制。
- 本机 Wi-Fi（en0）入站接口计数恒为 0（出站正常），不要把 `ifi_ibytes` 为 0 当成"无下行"；`MetricsService` 已做健康检查并在不可用时让 UI 显示 "—"。nettop 常驻需 147% CPU，禁止作为数据源。

## 打包与发版

- 规则唯一事实源是 `docs/RELEASING.md`：版本号从 git tag 读取；`make-app.sh` 缺 AppIcon.icns 必须失败；zip 用 `ditto`；签名固定 ad-hoc；DMG 布局在 `packaging/dmg/`，不依赖 Finder 自动化。
- CI 固定用 `macos-latest` + `astral-sh/setup-uv` + `uvx --from dmgbuild`；不要改回 `macos-14` 或 `pip3 install`。
- 发版前必须按 RELEASING.md 第 6 节预演并回收校验；发版只由维护者打 tag 触发，Agent 不得自行打 tag 发版，除非用户明确要求。
