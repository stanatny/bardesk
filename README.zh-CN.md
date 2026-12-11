# bardesk

**[English](README.md) | 简体中文**

Mac 上常驻置顶的系统仪表桌面。可以放在长条副屏，也可以使用常规显示器；自由选择皮肤与壁纸，用一个快捷键显示或隐藏。

**正式版 v0.2.0** · [下载 DMG](https://github.com/stanatny/bardesk/releases/download/v0.2.0/bardesk-0.2.0-macOS-arm64.dmg) · [下载 ZIP](https://github.com/stanatny/bardesk/releases/download/v0.2.0/bardesk-0.2.0-macOS-arm64.zip) · [发布说明](https://github.com/stanatny/bardesk/releases/tag/v0.2.0)

**Alpha v0.2.1-alpha.4** · [下载 DMG](https://github.com/stanatny/bardesk/releases/download/v0.2.1-alpha.4/bardesk-0.2.1-alpha.4-macOS-arm64.dmg) · [下载 ZIP](https://github.com/stanatny/bardesk/releases/download/v0.2.1-alpha.4/bardesk-0.2.1-alpha.4-macOS-arm64.zip) · [发布说明](https://github.com/stanatny/bardesk/releases/tag/v0.2.1-alpha.4)

支持 **Apple Silicon Mac，macOS 14 及以上**。个人开发者：**Stan Shan**。

以下截图来自原生应用，使用示例指标数据。

![皮肤 A · 刻度台，1920×480 长条屏](docs/assets/readme/skin-a-strip.png)

## 特性

- **两套皮肤。** 刻度台使用模拟仪表与平滑转动的三针时钟；点阵刻度使用 LED 柱、矩阵与带 24 小时标尺的点阵时钟。两套皮肤显示相同的指标。
- **组件。** 正式版 v0.2.0 有九个组件；Alpha.4 将功耗走势并入温控功耗，目录为八个。正式版包括： 时间、处理器、内存、网络、存储、图形处理器、电池、温控与功耗、功耗走势。温控组件集中显示分区温度、风扇转速、实时功耗与热压力；功耗走势展示最近 30 秒的变化。只为启用的组件采样。
- **自定义布局。** 从预设开始，或进入自定义模式，再开关组件、排序、调整跨列、网格与缩放。停用组件仍留在编辑器中，随时可以加回来。
- **四组动态壁纸。** 流动极光、宇宙星云、日冕风暴、深海流光，包含自然平移的银河、行星与彗星，以及有泳姿的鲸鱼和鱼群。静态图库单独提供 12 套内置主题、素色和自定义图片，也支持循环播放本地视频。
- **独立自动切换。** 动态与静态分别保存选择和轮播设置，按屏记忆。可以选择顺序或随机、参与轮播的内置壁纸及间隔；静态图片可设置 0–10 秒淡入淡出。
- **屏幕与窗口控制。** 选择显示器，全屏覆盖或设置自定义画布，停靠到九宫格任一位置；解锁后可以拖动和缩放。保持置顶与全局 `⌥ Esc` 快捷键控制窗口显示。
- **中英即时切换。** 在界面语言中选择跟随系统、简体中文或 English，无需重启。独立的关于页展示版本、构建和开发者信息。
- **静默更新。** 后台发现适用的新版本后只在菜单栏提示，不发系统通知。下载包校验通过后才替换，安装失败时自动回滚。

![皮肤 B · 点阵刻度，长条屏](docs/assets/readme/skin-b-strip.png)

## 布局与组件

四套预设覆盖常见排布：**精简 4 格**、**经典 5 格**、**开发者 6 格**和**宽屏 4×2 全量**。进入自定义模式会保留当前排布。也可以关闭所有组件，只显示壁纸；重启后仍保留空布局。

布局按显示器宽高比自动适配。常规屏使用页首大时钟和下方组件网格，超宽屏使用长条布局。组件、顺序、跨列、缩放、皮肤、壁纸和画布位置都按屏分别保存。

<table>
  <tr><th>刻度台 · 常规屏</th><th>点阵刻度 · 常规屏</th></tr>
  <tr>
    <td><img src="docs/assets/readme/skin-a-regular.png" alt="刻度台的页首时钟与组件网格" width="100%"></td>
    <td><img src="docs/assets/readme/skin-b-regular.png" alt="点阵刻度的页首时钟与组件网格" width="100%"></td>
  </tr>
</table>

传感器可用性取决于机型。台式机默认隐藏电池，除非手动启用；无法读取的指标显示 `—`。网络组件显示连接状态，并在驱动提供字节计数时展示实时上下行速率。

## 壁纸

在**背景 → 动态壁纸**或**静态壁纸**中选择。皮肤与壁纸相互独立。

![四组动态壁纸场景](docs/assets/readme/wallpaper-scenes.png)

每类壁纸菜单第一项都是**自动切换**，用分隔线与固定壁纸区分。轮播只使用当前类型的内置壁纸，不混合动态与静态。可选择每 15 / 30 / 60 分钟、每次唤醒，或 10 秒至 24 小时的自定义间隔；首次开启默认为每 15 分钟。

选择单张壁纸会暂停该类轮播。重新开启自动切换，会恢复已保存的间隔、顺序和范围。**动态背景与自动切换…**打开图库和详细设置，包括静态图片的过渡时长。素色、自定义图片和本地视频单独选择；视频自行循环播放。

低电量模式或开启「减弱动态效果」时，动态场景冻结；仪表盘隐藏或系统挂起时停止渲染。

## 配置 bardesk

点击菜单栏图标即可打开控制项：

| 菜单 | 功能 |
| --- | --- |
| **皮肤** | 刻度台或点阵刻度 |
| **背景** | 动态 / 静态壁纸、固定选择与自动切换 |
| **布局** | 预设与自定义模式 |
| **组件布局…**（`⌘ ,`） | 组件开关、顺序、跨列、网格与缩放 |
| **屏幕 / 重新选屏…** | 选择仪表盘所在的显示器 |
| **保持置顶 / 解锁窗口** | 窗口层级、拖动与缩放 |
| **界面语言** | 跟随系统、简体中文或 English |
| **检查更新 / 关于 bardesk** | 软件更新、版本与构建信息 |

设置窗口分为**组件布局**、**背景与屏幕**、**通用**三个页签。通用页提供开机启动、刷新间隔、网络显示模式、语言、快捷键与更新设置。

<table>
  <tr><th>自定义组件布局</th><th>壁纸图库与设置</th></tr>
  <tr>
    <td><img src="docs/assets/readme/custom-layout.png" alt="保留已启用和已停用组件的自定义布局编辑器" width="100%"></td>
    <td><img src="docs/assets/readme/wallpaper-gallery.png" alt="分开选择动态与静态壁纸的图库" width="100%"></td>
  </tr>
</table>

## 安装

从页首选择正式版或 Alpha。打开 DMG，把 `bardesk.app` 拖入 **应用程序**，再从应用程序目录启动。ZIP 中是同一份应用；手动替换旧版前，先退出正在运行的 bardesk。

### 首次启动：隐私与安全性放行

当前采用 **ad-hoc 签名**，没有 Developer ID 证书和 Apple 公证。如果 macOS 拦截首次打开：

1. 先尝试打开一次 `bardesk.app`。
2. 到 **系统设置 → 隐私与安全性**，向下找到 bardesk 的提示，点击 **仍要打开**。
3. 按提示验证身份，再确认 **打开**。

英文系统对应 **System Settings → Privacy & Security → Open Anyway**。这是允许这份下载的应用运行；系统会保存该应用的例外，后续可正常打开。步骤见 [Apple 官方说明](https://support.apple.com/en-us/102445)。

## 在应用内更新

下面的结果窗口步骤适用于 v0.2.1 Alpha 系列。正式版 v0.2.0 点击 **检查更新** 后开始检查，状态可在 **通用** 查看；发现更高正式版时，菜单会出现更新入口。

1. 点击菜单栏图标，选择 **检查更新**（英文 **Check for update**）。
2. 窗口会显示检查中、已是最新、错误原因，或可更新版本及发布说明。
3. 选择 **下载并安装**（英文 **Download and install**）。校验通过后应用会替换自身并重启，保留已有设置；替换失败时恢复旧版。

请运行「应用程序」等可写目录中的已安装副本，而非 DMG 内的副本。后台在启动 10 秒后及每 6 小时检查一次，只在菜单栏提示，安装由你确认；可在 **通用** 中关闭自动检查。

- **已安装 v0.2.1 Alpha.2 / Alpha.3：** 按上面的应用内步骤升级到 Alpha.4。
- **Alpha.4 及后续版本：** 接收更高版本的 Alpha 或正式版，按语义版本选择最新候选。例如 `0.2.1-alpha.4` 可提示升级到正式版 `0.2.1`；安装正式版后只接收正式版，不降级到较旧正式版。
- **正式版：** 只提供更高正式版。想体验本 Alpha 时，先手动安装一次 Alpha DMG。
- **v0.1.x，或持续遇到 API 错误的 Alpha.1：** 先手动安装当前 DMG 一次。新版更新器包含 API 请求失败时的备用目录。

校验文件与历史版本见 [Releases](https://github.com/stanatny/bardesk/releases)。将对应校验文件与 DMG 放在同一目录，例如：

```sh
shasum -a 256 -c bardesk-0.2.1-alpha.4-macOS-arm64.dmg.sha256
```

## Alpha.4：紧凑组件与清晰更新提示

本次测试版见 [Alpha.4 发布说明](https://github.com/stanatny/bardesk/releases/tag/v0.2.1-alpha.4)；正式版 v0.2.0 仍独立提供下载。

- 温控功耗默认 **一格**，30 秒功耗走势并入圆表；手动保存的两格继续生效。
- 圆形组件以已确认的时钟大小为基准，CPU 扇形额外放大 8%；内存、电池、网络保持自身比例，小画布精简冗余标注。
- 时间冒号按数字高度居中并调整间距，常规布局的大时钟同步修正。
- Alpha 可以提示更高的正式版，并在安装前说明通道变化；正式版不会提示 Alpha。

下图来自原生应用，使用示例指标数据：

![Alpha.4 刻度台，单格温控功耗与统一组件比例](https://raw.githubusercontent.com/stanatny/bardesk/v0.2.1-alpha.4/docs/assets/cpu-optical-20261211/after-seven.png)

![Alpha.4 点阵刻度，全部八个组件](https://raw.githubusercontent.com/stanatny/bardesk/v0.2.1-alpha.4/docs/assets/compact-components-20261211/matrix-eight.png)

旧 Alpha.1–3 的行为不会追溯改变，需安装新构建。详细记录见 [布局决定](https://github.com/stanatny/bardesk/blob/v0.2.1-alpha.4/docs/温控与功耗走势合并.md) 与 [Alpha.4 验收记录](https://github.com/stanatny/bardesk/blob/fix/portrait-layout/docs/发布记录-v0.2.1-alpha.4.md)。

## 从源码构建

只需 Apple 的 **Command Line Tools**，无需 Xcode 项目或第三方运行时依赖。

```sh
git clone https://github.com/stanatny/bardesk.git
cd bardesk
./scripts/make-app.sh        # build/bardesk.app
./scripts/install.sh         # 安装到 /Applications 并启动
./scripts/package.sh         # 生成分发 ZIP 和校验文件
./scripts/package-dmg.sh     # 生成分发 DMG 和校验文件
./scripts/test.sh            # Swift Testing 测试
```

应用使用 SwiftUI 和 AppKit，时钟动效使用 Core Animation，动态壁纸使用 Metal，本地视频使用 AVPlayer。指标数据源在后台按需运行；AppleSMC 与 IOHID 经小型 C 桥接只读访问。

硬件读数与设置保存在本机，没有分析统计 SDK。可选的更新检查和下载会访问 GitHub，可在**通用**页关闭自动检查。

10 分钟性能与睡眠完整测试、M4 Max 电池和传感器复测仍待完成。短时测量与既有验证保留在项目文档中，不代替这些检查。

## 文档

- [v0.2.0 发布说明](https://github.com/stanatny/bardesk/releases/tag/v0.2.0)
- [需求与交互设计](docs/需求与交互设计.md)
- [视觉设计方案](docs/视觉设计方案-v2.md)
- [技术调研底稿](docs/技术调研底稿.md)
- [组件与壁纸菜单调整](docs/组件合并与壁纸菜单.md)
- [打包与发版规则](docs/RELEASING.md)
- [贡献者 / Agent 指南](AGENTS.md)

## 路线图

- 自定义主题包
- 每块屏幕一个仪表盘窗口
- Intel 构建

## 许可证

[MIT](LICENSE)
