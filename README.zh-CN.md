# bardesk

**[English](README.md) | 简体中文**

把任意一块显示器——主屏下方的长条副屏，或者主屏本身——变成常驻置顶的系统仪表桌面：两套可切换的皮肤、按屏保存的主题、全局快捷键一键显示 / 隐藏。

![皮肤 A · 刻度台，1920×480 长条屏](docs/assets/readme/skin-a-strip.png)

## 特性

- **适配任何显示器。** 自动识别长条屏（1920×480 或任意 4:1 以上面板），首次启动也可手动选择；每块屏的选择分别记住。
- **两套皮肤，同一份数据。**
  - **皮肤 A · 刻度台**——12 小时三针表盘（Core Animation 平滑转动 + 外圈 24 小时当日进度弧）、按核心径向 CPU 仪表、等轴内存层、同心弧磁盘、双曲线网络图。
  - **皮肤 B · 点阵刻度**——点阵时钟 + 24 小时标尺、14 排 LED 核心柱、DIMM 托盘内存格、百格磁盘、30 柱网络图。
- **皮肤与背景独立选择。** 素色或任一内置主题（星云、极光、弱极光、赛博网格、液态金属、深海荧光、数据流），按屏保存。
- **默认置顶。** 仪表桌面铺满整块屏，盖住菜单栏和 Dock，并保持其他应用之上；关闭"保持置顶"后就是普通窗口。
- **全局快捷键。** `⌥ Esc`（可改）在任何应用里显示或隐藏仪表桌面。
- **实时指标，低开销。** 各核心 CPU、统一内存、磁盘占用、网络连接状态（Wi-Fi / 有线 / 蜂窝 / 未连接）每秒刷新；负载元素在 60% / 85% 处由绿转黄再转红。空闲 CPU 约 0.5%，内存约 35 MB。
- **原生、轻量。** 纯 Swift（SwiftUI + AppKit），Swift Package 工程，无 Xcode 项目、无第三方运行时依赖。支持 Apple Silicon Mac，macOS 14 及以上。

![皮肤 B · 点阵刻度，长条屏](docs/assets/readme/skin-b-strip.png)

## 下载与安装

预构建版本发布在 [Releases](https://github.com/stanatny/bardesk/releases) 页面：`.dmg`（经典的拖入应用程序窗口）和纯 `.zip`（`bardesk-<版本>-macOS-arm64.*`）。

bardesk **没有使用 Apple 开发者证书签名，也未做公证**，因此 macOS 会在首次启动时拦截。这是正常现象，允许一次之后即可正常使用：

1. 打开 `.dmg`，把 `bardesk.app` 拖到 **应用程序** 文件夹（或解压 `.zip` 后拖入）。
2. 双击 `bardesk.app`。macOS 弹出警告并拒绝打开——没关系，这一步是为了让系统记录这次尝试。
3. 打开 **系统设置 → 隐私与安全性**，滚动到 **安全性** 一栏，在 bardesk 的提示旁点击 **仍要打开**，输入密码或使用触控 ID 确认。
4. 再次双击 `bardesk.app`，确认 **打开**。

只需做一次。macOS 14 及更早版本也可以直接右键点击应用选择 **打开**。

也可以在终端执行（移除下载隔离标记）：

```bash
xattr -dr com.apple.quarantine /Applications/bardesk.app
```

> macOS 15（Sequoia）起 Apple 取消了对未识别应用的"右键 → 打开"快捷方式，**系统设置里的"仍要打开"** 是官方途径。你这边不需要任何 Apple 开发者账号。

## 快速上手

首次启动 bardesk 会询问要覆盖哪块屏幕（鼠标悬停某一行会在对应屏幕上闪一下色块）。之后直接在选定的屏幕上启动；只有该屏幕被移除时才会再次询问。

所有操作都在菜单栏图标里：

- **显示 / 隐藏**——`⌥ Esc`
- **皮肤**——刻度台 / 点阵刻度
- **背景**——素色或主题
- **屏幕**——把仪表桌面移到别的屏，或 *重新选屏…*
- **保持置顶**——盖住菜单栏和其他应用，或作为普通窗口
- **偏好设置…**——`⌘ ,`（保持置顶、开机启动、刷新间隔、网络格显示、目标屏幕、皮肤、背景、布局、缩放、快捷键）
- **打开日志文件**——`~/Library/Logs/bardesk/bardesk.log`
- **退出**

![皮肤 A，常规屏幕](docs/assets/readme/skin-a-regular.png)

## 布局

**长条布局（1920×480 等超宽面板）**——等宽五列：时间、CPU、内存、网络、磁盘。

**常规布局（标准屏幕）**——页首大时钟与日 / 周进度，下方等宽等高 4×2 网格；GPU、电池、功耗温度和一个扩展位为后续阶段预留。

布局按屏幕宽高比自动选择，也可在偏好中强制指定。内容随屏幕高度等比缩放，同一套桌面在 1× 低分屏和 Retina 屏上都清晰；每块屏可单独设置 75%–200% 的缩放覆盖。

![皮肤 B，常规屏幕](docs/assets/readme/skin-b-regular.png)

## 网络格

网络格显示系统连接状态——Wi-Fi、有线、蜂窝、其他、等待连接、未连接——由 `NWPathMonitor` 驱动，连接或断开的瞬间就会更新。

在系统能提供接口字节计数的机器上，网络格还会绘制实时上下行曲线（64 位 IFMIB 计数器）。部分 Wi-Fi 驱动不上报入站字节，bardesk 会检测到这一点并自动回退为仅显示状态，也可以在偏好中强制使用状态模式。

## 从源码构建

要求：Apple Silicon Mac，只需 **Command Line Tools**（`xcode-select --install`），不需要 Xcode。

```bash
git clone https://github.com/stanatny/bardesk.git
cd bardesk
./scripts/make-app.sh        # → build/bardesk.app
./scripts/install.sh         # 复制到 /Applications 并启动
./scripts/package.sh         # → dist/bardesk-<版本>-macOS-arm64.zip（用于分发）
```

构建脚本把 Swift Package 的 release 产物组装成 `.app`，并做 ad-hoc 签名——Apple Silicon 上必须有签名，但不需要任何证书。

单元测试用 Swift Testing，同样只需要 Command Line Tools：`./scripts/test.sh`。

## 实现概要

- **应用外壳**——AppKit 生命周期 + 菜单栏图标；仪表桌面是一个无边框 `NSWindow`，锁定在目标屏的 frame 上，置顶时层级高于菜单栏。
- **渲染**——只用 SwiftUI 形状与 Path（无 `Canvas`、无网页内核）；少量持续动画使用 Core Animation 图层。静态网格以可比较的背景层预渲染，每秒一次的指标刷新只重绘变化部分。
- **指标**——CPU 用 `host_processor_info`，内存用 `host_statistics64`，磁盘用 `URLResourceValues`，网络状态用 `NWPathMonitor`，流量用 IFMIB sysctl；全部在后台队列采样。
- **按屏配置**——布局、缩放、皮肤、背景按 `CGDirectDisplayID` 保存，并记录屏幕名 + 分辨率作为兜底，唤醒后显示器重新枚举也不会丢配置。

参考机器（M4 Max，1920×480 1× 面板）上的性能目标：空闲 CPU ≤ 1%，内存 footprint ≤ 80 MB。

## 文档

- [设计与技术方案](docs/视觉设计方案-v2.md)——皮肤、布局、网络状态、验收标准
- [需求与交互设计](docs/需求与交互设计.md)
- [技术调研底稿](docs/技术调研底稿.md)
- [贡献者 / Agent 指南](AGENTS.md)——构建约束、渲染规则、日志
- [打包与发版规则](docs/RELEASING.md)——版本号、DMG/zip 脚本、GitHub Actions 流程

## 路线图

- GPU、电池、功耗温度格（布局中已预留）
- 动效主题与自定义主题包
- 多屏同时显示（每块屏一个窗口）
- Intel 构建

## 许可证

[MIT](LICENSE)
