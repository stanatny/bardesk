# 打包与发版规则

本文是 bardesk 打包与发版的唯一事实源。规则之外的任何"我记得上次是这么发的"都不算数。

## 1. 产物

每次发版产出两类文件，文件名格式固定：

| 产物 | 文件名 | 用途 |
| --- | --- | --- |
| DMG | `bardesk-<版本>-macOS-arm64.dmg` | 主推：拖入 Applications 的安装窗口 |
| ZIP | `bardesk-<版本>-macOS-arm64.zip` | 备选：解压后手动拖入 |
| 校验 | 上述两者各一份 `.sha256` | 只记录裸文件名，可直接 `shasum -a 256 -c` |

版本号 = git tag 去掉 `v` 前缀（如 `v0.1.1` → `0.1.1`）。`CFBundleShortVersionString`、`CFBundleVersion`、产物文件名三者必须一致。

### 1.1 预发布版本（Alpha）

- **版本号**：`v<下一个正式版本号>-alpha.<序号>`，序号从 1 起递增，例如 `v0.2.0-alpha.1`、`v0.2.0-alpha.2`。这是 SemVer 2.0.0 的预发布版本，大小关系是 `0.2.0-alpha.2 < 0.2.0-alpha.10 < 0.2.0`。
- **三处一致照样适用**：tag、`CFBundleShortVersionString`、产物文件名都带 `-alpha.<序号>`，例如 `bardesk-0.2.0-alpha.1-macOS-arm64.dmg`。
- Alpha 标签在开发分支上创建，不合入 `main`。正式版从 `main` 发布。
- **Alpha 从首次公开起就是 Pre-release**。自 v0.2.6-alpha.3 起使用下方第 6 节的本地签名与草稿发布流程。
- 已发布的 v0.2.0 与 Alpha.1–4 只检查 `/releases/latest` 中的正式版，Alpha 之间仍需手动安装；真实 Alpha.4 升级至 v0.2.0 的记录属于旧客户端行为。v0.2.1 Alpha 系列采用第 5.2 节的新通道规则。
- 新通道客户端会在公开 Alpha Release 的 ZIP 与同名校验和上传齐全后发现它，`--latest=false` 不会阻止 Alpha 通道检查。当前兼容发布流程应先完成本地预演，再上传候选资产；回收验收前不交付下载链接，但不能把「尚未交付链接」视为客户端不可见。正式候选使用无 Alpha 后缀的 tag 并暂标 Pre-release，按第 1.2 节处理。
- 旧客户端可能仍会提示新版本，但无法跨签名自动安装。发布说明首段应提示手动安装。
- **发出去过的 Alpha 不重用序号**：修好后发下一个序号；要撤回就按第 6 节删除 Release 与 tag。构建失败、没有产生 Release 的 tag 可以删除后重打同一个序号。
- **Release 页面的说明用英文**：Alpha 使用当次的 `.github/release-notes-<版本>.md`（本轮为 `.1` 原始基线、`.2` 更新器修复基线、`.3` 合并组件目标包与 `.4` 本轮布局及更新优化）；正式版使用当次维护的英文说明，本次为 `.github/release-notes-v0.2.0.md`。当前 CI 会先生成提交说明，回收验收后写入最终版本。
- 发布前使用本地精确标签预演并从回收副本启动。禁止手动触发旧工作流。

### 1.2 正式版本与推广为 Latest

- **正式版同步主分支（D-093）**。用户明确要求发正式版时，授权包括合入并推送 `main`。核对开发分支和远端主分支的新提交后，从本地 `main` 预演，验收通过后将主分支和注释标签一起推送并核对两者的远端提交。遇到并行改动时先合并复核并重新预演，禁止强推。用户要求先看效果或暂停时，以其最新确认为准。Alpha 仍从开发分支发布。
- **历史授权（D-058）**：单硕已要求将已验收 Alpha.4 的逻辑合到主分支并发布正式版。现有 `v0.2.0` 保持原 tag 与资产，新版本为 `v0.2.1`；先合入 `main`，再完成回归、本地精确版本预演、CI、公开四资产回收与原生启动。新正式候选暂标 Pre-release、非 Latest，验收通过后才推广为 Latest，并验证真实 `v0.2.0 → v0.2.1` 与 `v0.2.1-alpha.4 → v0.2.1` 升级。Alpha.1–3 的旧二进制仍只接受 Alpha，不追溯改变行为；要转正式版需手动安装，或先升级到 Alpha.4。
- 正式版使用 `MAJOR.MINOR.PATCH` 三段号：不兼容变化递增 MAJOR，兼容的新功能递增 MINOR，兼容修复递增 PATCH。Alpha 去掉预发布后缀才是对应正式版，例如 `0.2.0-alpha.4 < 0.2.0`。已正式发布的版本不重用 tag，后续修复递增版本。
- 正式 tag 只从 `main` 创建。合入与发布须有用户明确授权；历史版本 v0.2.0 按 D-046 处理了菜单定位反馈并同步 README 和实际截图。M3 与目标机器复测的未完成状态单独记录，不能因获准正式发布就标为已通过。
- 旧 CI 会直接创建公开 Release。为避免尚未验收的包被应用内更新器发现，本次在推送 `v0.2.0` 后立即创建公开临时条目：`gh release create v0.2.0 --verify-tag --prerelease --latest=false --target main --notes-file <构建中说明>`。CI 通过既有同名附件上传分支补齐四个文件。
- CI 成功后回收 DMG、ZIP 和两份校验和，核对版本字段、源码修订、包标识、arm64、严格签名、图标、Applications 链接及实际启动。全部通过后执行 `gh release edit v0.2.0 --prerelease=false --latest=true --notes-file .github/release-notes-v0.2.0.md`，再核对 `/releases/latest` 指向 v0.2.0。从创建到推广的中间状态不交付为正式下载结果。
- 后续正式候选沿用这一路径并替换为当次版本号。无预发布后缀的正式 tag 暂标 `prerelease=true` 时，新客户端的正式通道因标记不符排除它，Alpha 通道因版本类型不符排除它；验收后再推广。v0.2.1 Alpha 系列使用第 5.2 节的新规则。
- 不依赖草稿保留未发布状态，也不手动触发当前工作流。推广前如有失败，停止推广并修正；正式发出后的修复使用下一个版本号。

### 1.3 两阶段 Alpha 升级验收

D-049 最初要求同源码双包；D-050 改为第二包包含组件合并；随后因用户反馈 Alpha.1 检查更新 HTTP 403，D-051 将实际验收顺序改为 Alpha.2 修复升级通道基线 → Alpha.3 组件合并目标。`v0.2.1-alpha.1` 保持 `ebaa35a0`，不移动 tag 或替换资产。Alpha.2 从该基线加入备用源和错误反馈，保留重复组件；Alpha.3 合入相同升级修复和组件合并。三个版本均为 Pre-release、非 Latest，不合并 `main`。

分别核对每次 CI ref、产物名、包内版本、源码修订及同版本 ZIP/DMG 内容一致性。Alpha.2/Alpha.3 使用不同源码，不要求跨版本可执行文件哈希相同。真实回收 Alpha.2 经实际 GitHub 资产升级至 Alpha.3，另以主 API 返回 403 的本地响应配合真实备用目录与真实下载资产，核对备用源升级和组件迁移。

备用目录位于 `update-feed` 分支的 `releases.json`，客户端先通过 GitHub 公开提交 Atom 解析最新提交，再经 GitHub Raw HTTPS 读取该提交的不可变目录；仅在资产回收验收后发布已验证的正式与 Alpha 条目，不存凭据。修改客户端来源或校验链要同步更新本文；发布后验证远端目录实际包含最新已验收版本，不能只验证本地文件。

## 2. 脚本

| 脚本 | 做什么 | 依赖 |
| --- | --- | --- |
| `scripts/make-app.sh` | `swift build -c release` → 组装 `build/bardesk.app`（Info.plist、资源包、AppIcon.icns）→ ad-hoc 签名 | Command Line Tools（`codesign`） |
| `scripts/package.sh` | `ditto` 打 zip + sha256 → `dist/` | make-app |
| `scripts/package-dmg.sh` | `dmgbuild` 生成带窗口布局的 DMG + sha256 → `dist/` | make-app；`dmgbuild`（`uvx --from dmgbuild` 自动获取，或已安装的 `dmgbuild`） |
| `scripts/verify-package-icons.py` | 解开 ZIP / 只读挂载 DMG，核对图标声明、ICNS 实际解码及卷的自定义图标标记 | Python 3、`sips`、`ditto`、`hdiutil` |
| `scripts/install.sh` | 本机安装到 `/Applications` 并启动（不是发版步骤） | make-app |

硬性规则：
- **AppIcon.icns 必须存在**。`make-app.sh` 先在构建出的资源包里找，找不到用 `Sources/bardesk/Resources/AppIcon.icns` 兜底，仍缺则直接失败——不允许再出现"无图标的 CI 包"。
- ZIP 与 DMG 生成后都运行 `verify-package-icons.py`，失败时不生成新的校验和。检查实际分发包里的 `CFBundleIconFile` 和可解码的 ICNS；DMG 还检查 `.VolumeIcon.icns` 与卷根目录的 custom-icon Finder 标记。可直接传 `.app` 做本地核对。已有挂载只复用、不卸载；脚本自行挂载的卷在结束时卸载。
- zip 用 `ditto -c -k --sequesterRsrc --keepParent`，不要用 `zip -r`（会丢 bundle 结构与签名）。
- `make-app.sh` 供开发构建。发行包必须使用 `release-app.sh` 及同一份已验签应用，详见第 4 节。
- 版本号只从 git tag 读取；未打 tag 的构建沿用最近一个 tag 的版本号（一个 tag 都没有时是 `0.0.0`），仅限本地使用。不回退到写死的旧版本号：那样更新器会把开发构建当成可以「升级」到更老的正式版。

## 3. DMG 窗口

- 布局配置：`packaging/dmg/settings.py`（dmgbuild 格式），背景图：`packaging/dmg/background.png`（660×400）。
- 窗口 660×400，图标 128 px；`bardesk.app` 在左（165, 205），`Applications` 快捷方式在右（495, 205），背景含箭头与提示文字。
- 布局通过直接写 `.DS_Store` 实现，**不依赖 Finder 自动化**，因此能在 CI runner 上运行。改布局只改 settings.py 和背景图，不要手工调 Finder。

### 3.1 三处图标的区别

- **应用图标**：`bardesk.app/Contents/Resources/AppIcon.icns`，由 `CFBundleIconFile` 声明；安装窗口里的应用与安装后的应用使用它。
- **挂载卷图标**：DMG 内的 `.VolumeIcon.icns` 与卷的 custom-icon Finder 标记；由 `settings.py` 的 `icon` 设置，挂载后显示品牌图标。
- **下载文件图标**：尚未挂载的 `.dmg` 文件在 Finder 中使用系统磁盘映像图标。给文件设置的自定义图标依赖资源叉和扩展属性，直接从 GitHub Releases 下载 DMG 不保留这类本机元数据，不能用本机贴图标的截图声称下载端已经修复。当前继续直接分发 DMG 与应用 ZIP，不额外套一层 ZIP。

2026-12-10 已回收核对 `v0.2.0-alpha.2` 发布实包：应用图标、卷图标及 Finder 标记均完整，系统可正常解码；外层 DMG 文件显示系统图标。`dmgbuild` 的 `icon` / `badge_icon` 均针对挂载卷，见 [dmgbuild 设置文档](https://dmgbuild.readthedocs.io/en/stable/settings/)。

## 4. 固定签名发布（D-097）

从 v0.2.6-alpha.3 开始，发布机使用同一张自签名代码签名证书和原应用标识。仓库只有叶证书 DER 的 SHA-256 指纹 `packaging/release-cert.sha256`。私钥、证书归档和口令不得放入仓库、日志、发行包或远端构建环境。保留独立的加密备份。证书丢失或到期时，先设计身份迁移，禁止静默重建。

`scripts/release-app.sh` 接受本机签名工具的绝对路径（`BARDESK_RELEASE_SIGNER`），默认使用发行机预置工具。工具只接收本次构建的应用绝对路径。签名后核对证书、默认身份要求、版本和源码修订。缺少身份时停止发布。未配置证书时，开发者可用 `scripts/make-app.sh` 本地试用。

旧工作流 `.github/workflows/release.yml` 仍会尝试发布并覆盖同名附件。发布提交按 [GitHub 跳过自动任务的规则](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/skip-workflow-runs) 标记 `[skip ci]`，本地跑全套测试与验包。脚本还会拒绝在旧工作流中生成发行资产。禁止重跑旧发布任务。以下仅保留原工作流环境记录。

已踩过并已固化的 runner 约束（不要改回去）：
- runner 用 `macos-latest`。`macos-14` 已不可用（报 "configuration 'macos-14-arm64-us-default' is not supported"）。
- runner 上的 `pip3` 是受管环境（PEP 668），`pip3 install` 会失败；`uvx` 也不是预装的，必须先 `astral-sh/setup-uv@v5`。
- GitHub 提示 macOS arm64 runner 可能排队较久，正常。

### 4.1 保留额度查询组件的身份

从 v0.2.6-alpha.5 的候选包开始，`scripts/release-app.sh` 调用 `scripts/make-app.sh --release`。单独运行后者只会组装待签名副本。开发构建保留本进程的存取方式，带有 `BardeskDevelopmentBuild` 标记的包不得发行。

- 主程序的发行证书沿用 D-097。内嵌的 `bardeskQuota` 是独立、启用强化运行时的本地签名 XPC 服务。固定证书签署的主程序绑定服务的确切 CDHash，服务要求调用者同时匹配主程序标识和发行证书。只对外层应用签发，禁止递归重签服务。
- 普通升级保留 `packaging/quota-service.cdhash` 对应的服务。默认从固定输入编译并核对哈希。也可把 `BARDESK_QUOTA_SERVICE` 指向已验收包中 `Contents/XPCServices/com.stanatny.bardesk.QuotaService.xpc` 的绝对路径，脚本会在复制前后校验。检查协议、数据源和安全修复是否要求新版服务，不用旧组件掩盖源码差异。
- D-102 要求新组件在 `XPCService` 下设置布尔值 `JoinExistingSession = true`，才能使用宿主的图形安全会话。只有历史 Alpha.5 和 Alpha.6 的原始组件按旧配置验收。重建或复用时须核对目标版本和固定指纹，不能为保留旧身份而省掉会话配置。
- D-103 将协议升级至 v2，旧协议组件不能与新主程序混用。隔离测试还要确认原条目拒读时不执行覆盖，另存后跨宿主可用、原值保持不变，回读失败或错误值不能切换，删除新条目后重启不退回旧条目。
- 如需更改组件，先运行 `python3 -B scripts/quota_service.py --candidate --for-version 0.2.6-alpha.7`（替换为首次使用该组件的实际版本号），核对产物与变更。不传版本号仅输出指纹。按首次启用版本和新 CDHash 追加记录，保留历史行。不得只为消除构建失败就更换指纹。复核 ZIP 与 DMG 的组件指纹、客户端证书约束和严格签名。用两版主程序和隔离钥匙串验证读写、静默拒绝及错误签名被拒。
- 从 v0.2.6-alpha.6 起，首次切换到独立组件或组件本身变化时，静默访问受阻的已连接来源可逐项请求一次授权。拒绝后在设置里留空密钥点击「测试连接」可手动重试。验收需确认能读到额度。不得删除重建旧条目、放宽钥匙串权限或把失败的请求转给主程序读取。外部 CLI 的登录由各客户端管理。

## 5. 签名与用户安装

不发 Developer ID、不公证（需要 Apple Developer Program，当前不做）。用户首次启动被拦截时，先打开应用一次，再走 **系统设置 → 隐私与安全性 → 仍要打开** 并确认打开；这是该应用的 Gatekeeper 例外，见 [Apple 官方说明](https://support.apple.com/en-us/102445)。README 的安装步骤必须与此一致。调研全文见 [distribution.md](distribution.md)。

### 5.1 已发布客户端的应用内更新（v0.2.0 与 Alpha.1–4）

- 应用启动 10 秒后与之后每 6 小时请求 `https://api.github.com/repos/stanatny/bardesk/releases/latest`（`User-Agent: bardesk/<版本>`），只接受 `draft == false && prerelease == false` 且版本严格大于当前版本的发布。
- 每个正式 Release **必须同时带 zip 与同名的 `.sha256`**（客户端优先取 `bardesk-<版本>-macOS-arm64.zip`），缺一则客户端不提示这次更新。DMG 不参与应用内更新。
- 客户端的校验顺序：SHA-256 → `ditto -x -k` 解压 → `CFBundleIdentifier` → `CFBundleShortVersionString` 等于发布版本 → `codesign --verify --deep --strict` → 签名身份与运行中的应用一致（identifier、team identifier、签名类型）→ 运行位置可写。
- 第 1 节「版本号三处一致」因此多了一层含义：`CFBundleShortVersionString` 必须等于 tag 去掉 `v`，否则更新包会被拒。
- ad-hoc 签名的应用带着下载隔离标记启动时会被 Gatekeeper 拦下（M2 演练有实测截图）。替换脚本在全部校验通过之后去掉新版的隔离标记。**将来若改为 Developer ID 签名并公证，要去掉这一步，并把签名身份比对收紧到 team identifier**（见 `DECISIONS.md` D-034）。
- 端到端演练：`./scripts/update-drill.sh`，核对 `python3 scripts/verify-update-drill.py build/update-drill`。模拟旧版本号的副本用于测试替换与回滚，不证明真正的旧版具备更新器。
- v0.1.x 没有更新器，需手动安装 v0.2.0 一次。v0.2.0 正式推广后，隔离运行的真实 Alpha.4 包已检出、安装并重启为 v0.2.0，见 [发布记录](发布记录-v0.2.0.md)。这是旧二进制访问稳定版的实测，不证明新通道规则已经发布。

### 5.2 v0.2.1-alpha.1–3 的更新优化

- 更新源改为 `https://api.github.com/repos/stanatny/bardesk/releases?per_page=100`，正式与 Alpha 通道都沿 `Link` 响应头的下一页读取完整列表，再比较语义版本；不按发布时间、列表首项或 GitHub Latest 标记选版本。请求继续使用 `User-Agent: bardesk/<版本>`。
- 通道取自当前安装包版本。Alpha 的首个点分预发布标识必须恰好为 `alpha`，且 Release 必须为 `draft=false && prerelease=true`；正式版只接受不带 SemVer 预发布标识、且 `draft=false && prerelease=false` 的 Release。两个通道都要求候选版本严格更高；Beta 等其他预发布类型不隐式进入任一通道。
- 先选同通道最高版本，再检查 ZIP 与同名 `.sha256`。最新版缺附件时明确显示失败，不退回旧候选，也不显示「已是最新」。DMG 仍不参与应用内更新，第 5.1 节的安装校验与回滚要求继续生效。
- 手动点击「检查更新」立即打开窗口，先显示检查中；没有更高版本时显示当前版本已是该通道最新，有更新时展示版本与发布说明，并由用户确认「下载并安装」。检查失败显示原因并允许重试；已有更新时保留候选，同时显示本次检查失败。检查本身不会下载或安装。
- 自动检查仍为启动 10 秒后及每 6 小时一次；只更新菜单栏提示，不主动弹窗或发送系统通知。关闭自动检查不会禁用手动检查。

这些规则从 v0.2.1-alpha.1 开始适用。已发布的 v0.2.0 与 Alpha.1–4 继续按第 5.1 节运行。

### 5.3 v0.2.1-alpha.2 起的备用目录

主 API 请求失败时，完整改用同一仓库 `update-feed` 分支的公开目录，不混用两源的分页结果。客户端先读取 `https://github.com/stanatny/bardesk/commits/update-feed.atom` 的最新提交，再请求该提交固定路径的 `releases.json`，避免直接读取分支 raw URL 的旧缓存。目录只登记已回收验收的发布资产；同通道筛选、用户确认及安装校验继续生效。

HTTP 403 与已证实的限流分别提示；备用源也失败时保留主请求原因并允许重试。用户截图本身不能证明限流。具体实验与维护入口见 [HTTP 403 与备用目录](更新检查HTTP403与备用目录.md)。Alpha.1 不含该修复，若其 API 持续失败，先手动安装 Alpha.2。

### 5.4 v0.2.1-alpha.4 起：Alpha 可升正式版

Alpha.4 起允许 Alpha 接收更高版本的 Alpha 或正式版；正式版继续只接收更高正式版。候选仍要求版本、Draft / Pre-release 标记一致并排除 Beta 等其他类型，按有效候选的最高 SemVer 选择。相同核心版本下正式版高于 Alpha，例如 `0.2.1-alpha.3 → 0.2.1`；较旧正式版不提供降级。若更高核心版本的 Alpha 同时存在，最高 SemVer 规则仍会选中它，不另设正式版优先级。

Alpha 升正式版时，结果窗口明确提示目标是正式版及后续通道变化，确认前不下载。原安装校验与回滚链继续生效。目录已包含正式版与 Alpha，不需改 feed 格式。Alpha.4 发布前的本机演练使用模拟 `0.2.1`，当时尚未公开该正式版；正式 v0.2.1 已按 D-058 发布并完成真实升级验收。已发布 v0.2.1-alpha.1–3 保持原行为。单硕已按 D-057 验收样式并授权本轮 Alpha.4；发布记录见 [Alpha.4](发布记录-v0.2.1-alpha.4.md)。

### 5.5 v0.2.5 起可选择接收 Alpha（D-094）

在「设置 → 通用 → 软件更新」或检查更新窗口切换「接收 Alpha 版本」。正式版默认关闭。没有保存过选择的 Alpha 安装沿用 5.4，用户手动切换后记住选择。启用时比较正式版和 Alpha，只提示高于当前版本的最新一版。关闭时只提示更高的正式版，不降级。自动检查时间和安装确认流程保持不变。

验收时，给同一目录同时放入更高的正式版和更新的 Alpha。验证切换后菜单和窗口显示对应版本，关闭时不能从旧请求或错误回退中恢复 Alpha 提示。用独立设置域演练从正式版升级到 Alpha，再关闭选项并升级至正式版，重启后复查偏好。已发布的 v0.2.4 没有此开关。

### 5.6 v0.2.6-alpha.6 起所有版本默认只接收正式版（D-100）

仅当「接收 Alpha 版本」已明确开启时，才从更高的正式版和 Alpha 中选择最高版本。未设置和明确关闭均只接收更高的正式版，包括当前 Alpha 对应的正式版。检查方式和目录来源不影响选择。取消勾选后须立即撤下已有的 Alpha 候选。

检查更新的规则由运行中的版本决定。Alpha.5 的自动勾选不等于保存了偏好。测试升级前可先取消再勾选一次，重启后复核。普通升级按 4.1 复用已验收的额度查询组件。

## 6. 发版步骤（维护者）

1. 完成测试，在干净的隔离副本对候选提交打本地注释标签。要求精确版本，禁止覆盖已发布标签。
2. 运行 `./scripts/package.sh && ./scripts/package-dmg.sh --reuse`。用 `verify-release-assets.py` 核对同一次构建的两包和校验文件。隔离启动，验证新旧身份切换、异证书拒绝、同证书升级及配置保留。
3. 核对远端后原子推送开发分支与 Alpha 标签。正式版按 D-093 用 main。确认标签解引用后的提交等于验包修订，旧工作流没有并发发布任务。
4. 用 `gh release create --verify-tag --draft --prerelease --latest=false` 配合标签、英文说明及四份附件创建草稿。检查资产名、内容、摘要和通道，核对无误才公开为非 Latest 预发布。
5. 重新下载公开附件，复核签名、版本、架构、程序、资源与应用启动，校验匿名下载。正式候选按第 1.2 节推广，Alpha 保留 Pre-release。按第 6.1 节更新并验证备用目录。
6. 旧临时签名用户需要退出应用后手动覆盖安装一次。原密钥可能逐条要求再次授权。新签名链比较叶证书、应用标识、Team ID 和身份要求，替换前复核两份应用的具体构建。CLI 自管的账号不受此授权覆盖。

v0.2.6 正式版沿用 Alpha.7 的签名及额度服务。旧临时签名版本需要手动覆盖一次。按 D-104 发布，验收后以 [Latest](https://github.com/stanatny/bardesk/releases/latest) 为准。

上一正式版 [v0.2.5](发布记录-v0.2.5.md)。main 和正式标签一起推送至 [cde9e5d6](https://github.com/stanatny/bardesk/commit/cde9e5d627e21437c199fbe3bb8c8309f1f42882)。两条旧版在线升级、默认关闭 Alpha 和备用目录均已验收。

上一正式版 [v0.2.4](发布记录-v0.2.4.md)。按 D-093 将 main 与正式标签一起推送到 [99080915](https://github.com/stanatny/bardesk/commit/990809153287b054903c18c32ea1eac9531a6a4c)。已验收 v0.2.3 和 v0.2.4-alpha.7 两条在线升级及备用更新目录。构建任务排队取消后采用本机精确标签构建，禁止重跑覆盖附件。

上一正式版 [v0.2.3](发布记录-v0.2.3.md)。按 D-070 从 main 的 [51de9bbd](https://github.com/stanatny/bardesk/commit/51de9bbd173386e2ad7b14585f70350a112183c8) 发布。v0.2.2 和 v0.2.2-alpha.3 应用内升级、按屏配置迁移及备用目录均已验收。

上一正式版 [v0.2.2](发布记录-v0.2.2.md) 按 D-068 从 main 的 [94d307f5](https://github.com/stanatny/bardesk/commit/94d307f570bb76d1e42e90e162091d205de9cbf9) 发布。v0.2.1 和 v0.2.2-alpha.3 应用内升级与备用目录均已验收。

上一版本：D-058 的 `v0.2.1` 已从 main 冻结为 `ef0fabfbaeb5208b37def519480a94964a09cbd0`，main 与注释 tag 已原子推送。130 项测试 / 23 组套件、精确本地预演、CI `48725548145`、公开四资产回收与原生启动通过，候选已从临时 Pre-release 推广为正式版 Latest v0.2.1。独立目录、远端标记、README 和历史资产核对通过；真实 Alpha.4 和旧正式 v0.2.0 两条升级、配置重载以及当前正式版受控 403 备用检查均通过，发布验收已完成，见 [v0.2.1 发布记录](发布记录-v0.2.1.md)。

前一稳定版 `v0.2.0` 的 tag `bf9896dc`、CI 48549218415、四资产回收、实际启动和真实旧 Alpha.4 升级证据保留，见 [v0.2.0 记录](发布记录-v0.2.0.md)。旧版本与 Alpha 资产均不覆盖。

### 6.1 资产报告与目录维护

先下载四份公开资产到工程 `.local/<本轮版本>/download/`，再将其上级目录作为 `OUTDIR` 执行验证。`OUTDIR` 此时只能含正常的 `download/` 目录，不得含旧报告、已回收应用或符号链接。版本和源码提交须来自实际 tag。下面的变量值按本轮候选设置：

```sh
python3 scripts/verify-release-assets.py "$VERSION" "$OUTDIR" "$SOURCE_COMMIT"
python3 scripts/publish-update-feed.py --alpha "$ALPHA_TAG" --alpha-verification "$ALPHA_REPORT" --stable-verification "$STABLE_REPORT"
```

第二条默认仅生成本地候选，不写分支。检查报告与候选后，加 `--publish` 才向独立 `update-feed` 分支提交、推送；新正式版必须提供其验证报告，未变动的已验证正式资产可复用目录记录。脚本核对远端资产摘要与 tag 修订，拒绝降级和强制覆盖。发布后核对 Atom 提交与固定 JSON，再用实际发布包验证正常和 API 失败两条更新路径。

本轮 Alpha.2 的托管作业因 Runner 容量不足在任何步骤前结束，按 D-052 使用精确 tag 的本地包首次上传，并完成公开回收校验；Alpha.3 使用成功的 CI 包。该次例外不改变日常 CI 规则。不得重跑 Alpha.2 的旧上传工作流覆盖已发布资产，详见 [两阶段发布记录](发布记录-v0.2.1-Alpha双包.md)。

## 7. 变更本文的时机

runner 标签、工具安装方式、签名策略、DMG 布局、产物命名、客户端更新校验链（第 5.1 节）任一变化，必须同步修改本文与对应脚本，在同一次提交里完成。


## 屏幕控制 Alpha（D-059，2026-12-14）

`feat/screen-controls-alpha` 从 main `4213487` 创建；单硕已授权本轮四项修正后直接提交、推送与发布 Pre-release，不合并 main，也不另设截图确认。版本为 `v0.2.2-alpha.1`，正式 Latest 仍为 v0.2.1。

154 项测试 / 28 组套件及 release 构建通过；屏幕状态原生验证采用受控进程内清单，不修改真实显示器或系统登录项。源码 `4b44eca8263054490a7e67197a8dc5567788b61c` 与注释 tag 已原子推送，精确本地四资产与 About / 仪表盘、同版五态及缺失目标冷启动通过，CI `49212670595` 成功。公开四资产回收、About / 仪表盘 / 正常退出及公开实包五态和两种缺失目标冷启动已通过；原生选屏器和 About 已人工核对。保持 Pre-release / 非 Latest，目录 `8a75264b2c73144053c942a2f585400a6bfcb775` 已发布正式 v0.2.1 与本 Alpha。独立远端核对、真实 Alpha 升级和正式通道隔离检查通过。最终记录见 [本轮 Alpha](发布记录-v0.2.2-alpha.1.md)。

## 十款动态壁纸 Alpha（D-061，2026-12-14）

`v0.2.2-alpha.2` 从 `design/dynamic-wallpapers-ten` 的 `af8ba8b8` 发布为 Pre-release。公开包回收、十款壁纸原生播放、Alpha.1 升级和正式版通道隔离验证通过。备用目录已更新到 `b803f58d`，正式 Latest 仍为 v0.2.1。详见 [发布记录](发布记录-v0.2.2-alpha.2.md)。

## 壁纸图库 Alpha（D-064，2026-12-14）

`v0.2.2-alpha.3` 从 `design/still-wallpaper-gallery` 的 `61915970` 发布为 Pre-release。公开资产回收、Alpha.2 升级和自定义轮播验证通过。备用目录已更新到 `d47a683b`。正式 Latest 保留 v0.2.1，普通检查与受控 403 均未提示 Alpha。初始选页差异见 Q54。详见 [发布记录](发布记录-v0.2.2-alpha.3.md)。
