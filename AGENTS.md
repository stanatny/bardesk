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
- v0.2.0 期间（单硕 2026-12-09 授权，见 D-028）：每完成一个里程碑把提交推送到 `feat/v0.2.0` 并在原飞书话题汇报；仍然不打 tag、不发 Release、不合并 `main`。
- 改动测试后用 `./scripts/test.sh` 跑测试（Swift Testing；纯 CLT 没有 XCTest）。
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
- 性能预算以 `footprint -p <pid>` 与 `top -l 4 -s 2 -pid <pid>` 稳态为准：footprint ≤ 80 MB、空闲 CPU ≤ 1%。测稳态时窗口必须真实可见（日志里核对 `window.occlusionState`），被遮挡时的占用不算数。
- macOS 上 SwiftUI 的 `editMode` 环境不可用；`List` 的 `onMove` 在 macOS 上不需要编辑态即可拖拽排序。
- `CAGradientLayer` 的 `.radial` 在本机（macOS 27.2）没有径向衰减：整层只显示第一个颜色，图层边界处有硬边（五组参数对照过）。径向光晕用 CoreGraphics 画成小位图再放大；`.axial` 正常。
- 用 `MTKView` 做叠加层时 `clearColor` 的 alpha 必须是 0，alpha 混合设 source `.one` / destination `.zero`，否则会盖住下面的内容。MTKView 与视频视图被移出视图树后不会自己停，在 `viewWillMove(toWindow: nil)` 里暂停。
- Command Line Tools 没有 `metal` 编译器，`.metal` 文件编译不了；着色器源码内嵌为字符串，运行时 `makeLibrary(source:)`，失败时降级。
- 弹出菜单后截图：`NSMenu.popUp` 是同步的，截图定时器在它的事件跟踪循环里触发，回调里用 `MainActor.assumeIsolated` 同步执行；`Task { @MainActor }` 在那个嵌套循环里不会被调度，进程会停在菜单跟踪上。
- 单元测试进程的 `Bundle.main` 是工具链里的 `swiftpm-testing-helper`，资源查找会回退到 SwiftPM 生成的 `Bundle.module`（见 `Resources.swift`）。

## 硬件采集（v0.2.0 实测得出）

- 系统接口经 `Sources/CBridge/`（C 桥接 target）调用，Swift 侧不直接声明私有符号；只使用只读命令。
- AppleSMC 参数结构体必须恰好 80 字节（偏移见 `smc_bridge.c` 的 `_Static_assert`）。输入、输出必须是两块独立缓冲，复用同一块会让内核回写的状态码盖掉命令字节。读数据（子命令 5）前必须先读键信息（子命令 9）并回填 `dataSize / typeCode / attributes`。连接在进程内复用，不要每秒开关。
- 按序号枚举键表用只读子命令 8（`bd_smc_key_at_index`），键数读 `#KEY`（SMC 的整数是大端）。枚举只在采样线程上做一次（本机 2066 个键），不要放到主线程。
- IOHID 温度：客户端必须先调度到某个 runloop 再取事件，否则进程崩溃；`IOHIDServiceClientCopyEvent` 的 field 参数必须传 0。全部 IOHID 调用固定在 `IOHIDThermalClient` 的专用线程上，其他线程只读加锁快照。IOHID 的传感器名只有 `PMU tdie*`、`PMU tdev*`、`NAND …` 这类原始名称。皮肤 B 的分区名（CPU-P / CPU-E / GPU / PMU / SSD）由 `ThermalZones` 按 AppleSMC 的集群温度键（`Tp*` / `Te*` / `Tg*`）对出来，三个集群缺任何一个就整组回退到原始家族名（D-037）；不要在别处硬编码别的对应关系。
- macOS 27 SDK 已没有 `IOServiceGetMatchingIterator`；GPU 用 `IOServiceGetMatchingService` 取第一个 `IOAccelerator`。
- 本机 CLT 的 SwiftPM 是新构建布局，`.build/release` 是指向 `out/Products/Release` 的符号链接；列目录前先解析符号链接并按目录 URL 处理，否则资源查找会静默失败。

## 调试运行

- 自截、探针一律带 `BARDESK_DEFAULTS_SUITE=<独立套件名>` 和 `BARDESK_SCREEN=<屏>`，并设 `BARDESK_EXIT_AFTER` 自动退出；不要用真实设置域做调试运行，也不要让调试实例常驻。环境变量清单见 `Sources/bardesk/DebugOptions.swift` 顶部注释。
- 截图只经 `CBridge` 的 `bd_create_window_image` / `bd_create_screen_image`；不要在 Swift 里直接调用 `CGWindowListCreateImage`（已弃用，会引入告警）。
- 动效画面只能靠真实窗口自截核对：离屏渲染（`BARDESK_RENDER_PNG`）不画 AppKit 视图，轻量动态、着色器与视频三档在离屏图里都是静态的。

## 日志与诊断

- 运行日志用 `Log.info/warn/error` 写入 `~/Library/Logs/bardesk/bardesk.log`（英文，结构化：事件 + 屏幕列表 + 原因）。关键事件必记：启动、绑定/重绑、窗口显示/隐藏及原因、热键、选屏、采样失败。
- 排查显示问题先用日志，再用 `BARDESK_SELF_CAPTURE=/path.png <app二进制>` 自截窗口拿真实像素。
- D-059 起目标屏从清单消失即隐藏仪表盘，不再等待旧的 1.5 秒宽限，也不自动弹出选屏器。保留所选屏幕的稳定 UUID；没有 UUID 的旧档仅按精确 ID 匹配，不按同名同尺寸猜测。重连只恢复选中状态，须用户手动 Show 才显示；用户期间改选新屏则保留新选择。同一块屏不得重复贴附 / 置顶（会造成闪烁）。
- 启动顺序是「先确定目标屏，再订阅 `binder.$target`」。反过来会让订阅时的首个空值被延后投递，此时已被标记为「有过目标屏」，会误判成目标屏丢失而闪出选屏面板。

## 背景引擎与静默更新（v0.2.0）

- D-039 的 Dynamic / Still 分类继续生效；D-040 的动态目录为极光 / 星云 / 日冕 / 深海四组。内置艺术纹理经 Metal 24fps 绘制；极光保留已认可版本，深海和日冕采用材质动画与场景元素。D-041 按用户要求将银河改为自然平移，不再做局部旋涡；这一例外只适用于银河。D-042 要求鲸鱼有局部泳姿；静态壁纸过渡时长按屏配置，旧值默认 1.2 秒。旧光球移除，旧 `dynamic-orbs` 与未发布的 `dynamic-horizon` 标识迁到日冕。静态不创建动态引擎；两类分别保存选择与轮播配置，自动切换只取当前类型目录。低电量与减弱动态效果冻结当前场景，隐藏时连场景切换触发的单帧绘制也禁止。

- 背景动效只走两条路：Core Animation 图层动画（`CABasicAnimation` 无限循环）或 Metal。不要用 `TimelineView` 或 SwiftUI 隐式动画驱动持续动效；静态切换的可配置交叉淡化（默认 1.2 秒）是偶发动画，可以走 SwiftUI。
- 实际生效的档位由 `BackgroundPolicy.effectiveMotion` 决定（低电量、减弱动态效果），规则是纯函数，改动要同步 `BackgroundAndUpdateTests`。
- 动效层一律 `hitTest` 返回 `nil`，不抢仪表盘的点击。
- 更新器不引入任何三方框架，不发系统通知。v0.2.1 Alpha.1 起已按安装包版本严格分通道：Alpha 只接收 Alpha tag 且 GitHub 标记为 Pre-release 的版本；正式版只接收无 SemVer 预发布标识且未标 Pre-release 的版本，两者都排除草稿。默认读取 `/releases?per_page=100` 的完整分页目录，选择同通道最高语义版本；最新版缺 ZIP 或同名校验和时明确失败。v0.2.0 及 v0.2.0-alpha.1–4 的 `/releases/latest` 行为仅作为历史事实保留。
- v0.2.1-alpha.2 / Alpha.3 已包含备用目录：主目录整体失败后，先从固定仓库的公开提交 Atom 校验最新 40 位提交标识，再读取该提交的不可变 Raw HTTPS `releases.json`；不依赖会缓存旧数据的分支 Raw 地址，不跟随 Atom 中的任意链接，不要求用户填写 token。两个来源都失败时保留主请求原因；普通 403 不能直接归因为限流。备用目录只登记回收验收通过的正式版与 Alpha；调试 API 覆盖默认禁用生产备用源，除非显式配置。详见 `docs/RELEASING.md` 5.1–5.3 节和 `docs/更新检查HTTP403与备用目录.md`。
- 校验顺序不能省：同通道与版本过滤 → ZIP / 校验和配对 → SHA-256 → 解压 → 包标识 → 版本号 → `codesign --verify` → 签名身份与运行中的 app 一致 → 位置可写。替换脚本里的路径全部走参数，不拼进脚本文本。手动检查立即展示检查中、已是最新、可更新或失败；下载与安装须由用户确认。自动检查保持启动 10 秒后及每 6 小时一次，后台检查不主动弹窗。
- D-053 / D-055 的未发布候选以用户认可的时钟可见外径为图形基准，GPU、存储、温控及网络状态圆对齐外径与中心；CPU 开放扇形按 D-056 额外放大 8% 作视觉补偿，不再要求外圈严格等宽；内存、电池和网络曲线保留造型比例与小尺寸可读空间。温控功耗默认一格，用户显式两格继续生效；圆内保留 30 秒走势，不恢复上下两块布局。已认可的时间冒号保持 cap-height 居中、独立留白与清晰圆点。单硕已按 D-057 验收并授权发布 v0.2.1-alpha.4；按预演、公开回收和真实升级门禁执行，仍不合并运行代码到 main。
- v0.2.1-alpha.4 的 D-054 更新规则允许 Alpha 接收版本严格更高的 Alpha 或正式版，正式版仍只接收更高正式版；按有效候选的最高 SemVer 选择，不降级到较旧正式版。Alpha 升正式版窗口必须明确说明安装后切到正式通道，安装仍须确认。已发布 v0.2.1-alpha.1–3 的二进制不追溯改变，旧通道规则作为版本历史保留。
- D-094 调整 D-054 的通道选择（默认值已由 D-100 修订）。正式版默认关闭「接收 Alpha 版本」，未设置的 Alpha 安装沿用原行为。用户明确选择后跨重启和升级保持。手动与自动检查、主目录与备用目录使用相同偏好及严格升序规则。
- D-101 修订 D-099 的首次授权。已连接的 API Key 来源静默读取受阻时，每个来源对同一查询组件仅自动请求一次交互验证。不得把签名或传输失败当作授权请求，不得降级为主程序读取密钥。
- D-100 从 v0.2.6-alpha.6 起，任何安装版本都只有明确勾选「接收 Alpha 版本」后才接收 Alpha。未设置或关闭时只允许升级到更高的正式版，包括当前 Alpha 对应的正式版。
- D-097 起，发行包共用固定自签名证书。升级校验完整叶证书、应用标识和身份要求，临时签名只用于开发或历史版本验证。
- 演练更新流程必须运行打包后的 `.app`，带独立的 `BARDESK_DEFAULTS_SUITE`、`BARDESK_SCREEN` 与 `BARDESK_UPDATE_REOPEN=exec`（让重启后的版本继承调试环境，不碰用户真实设置，也不常驻）。入口 `./scripts/update-drill.sh`，核对 `python3 scripts/verify-update-drill.py build/update-drill`。

## 网络计数注意事项

- v2 网络格按系统路径展示连接状态。以下是 v1 速率组件的历史限制。
- 本机 Wi-Fi（en0）入站接口计数恒为 0（出站正常），不要把 `ifi_ibytes` 为 0 当成"无下行"；`MetricsService` 已做健康检查并在不可用时让 UI 显示 "—"。nettop 常驻需 147% CPU，禁止作为数据源。

## 打包与发版

- 测试版交付（2026-12-28 起）：先在本地打包，检查实际界面截图，验收后在飞书发送效果截图和验证结论。测试包留在本地，不在飞书上传安装包或压缩包。等用户明确要求发布 Alpha 后再走发布流程，发布后由用户自行升级。
- 正式版发布同时推送主分支（D-093）。用户明确要求发正式版时，将通过验收的代码合入并推送到远端 `main`，核对主分支和正式标签指向同一源码提交。只推标签不算完成。用户暂停发版时停止发布，待重新确认。Alpha 保持开发分支发布。

- D-059（单硕 2026-12-14，`om_x100b7ec2fe47cca0b37f3944fc00b18`）授权从 main `4213487` 新建 `feat/screen-controls-alpha`，合并 Screens / Reselect 入口、调整断屏与重连行为、提高选屏面板层级，并提供默认关闭的开机启动入口。完成后直接提交、推送并发布 `v0.2.2-alpha.1` Pre-release，无需另一次截图确认，不合并 main；正式 Latest 保持 v0.2.1。登录项只在用户动作时注册或注销，等待系统批准时保留请求状态并提供系统设置入口。原生注入清单回归不代替实体多屏拔插验收。
- D-058（单硕 2026-12-11，`om_x100b7e8d47a71cacb4f432d9fb583c5`）已授权将通过 Alpha.4 验收的代码合入 `main` 并发布新正式版 `v0.2.1`。此前 Alpha 阶段不合并 `main` 的限制仅作为历史阶段规则保留；现有 `v0.2.0` 与 Alpha tag、资产不得覆盖。正式候选先标 Pre-release、非 Latest，公开实包回收与启动通过后再推广，并核对旧正式版和 Alpha.4 的真实升级。
- 规则唯一事实源是 `docs/RELEASING.md`：版本号从 git tag 读取；`make-app.sh` 缺 AppIcon.icns 必须失败；zip 用 `ditto`；发行签名按 D-097 核对固定指纹；DMG 布局在 `packaging/dmg/`，不依赖 Finder 自动化。
- CI 固定用 `macos-latest` + `astral-sh/setup-uv` + `uvx --from dmgbuild`；不要改回 `macos-14` 或 `pip3 install`。
- 发版前必须按 RELEASING.md 第 6 节预演并回收校验；发版只由维护者打 tag 触发，Agent 不得自行打 tag 发版，除非用户明确要求。
- D-040 的当次交付顺序：先在原飞书话题内联展示四组真实效果图，等待单硕明确确认；确认后按既有发版预演规则发布下一个 Alpha，交付 Releases 下载链接。视觉确认前不打新 tag、不建 Release；当次不发送文件或安装包附件。确认后的条件授权不包含合并 `main`。
- Alpha 必须是非 Latest 的 Pre-release。第 6 节要求从本地签名副本发布，不能让旧工作流发布或覆盖附件。
