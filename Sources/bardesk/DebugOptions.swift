import AppKit

/// 持久化存储入口。调试运行可用 BARDESK_DEFAULTS_SUITE 指定一套独立的 UserDefaults，
/// 使自截 / 探针完全不读写用户的真实设置；未指定时就是标准存储。
enum BardeskDefaults {
    static let standard: UserDefaults = {
        let suite = ProcessInfo.processInfo.environment["BARDESK_DEFAULTS_SUITE"] ?? ""
        if !suite.isEmpty, let defaults = UserDefaults(suiteName: suite) {
            return defaults
        }
        return UserDefaults.standard
    }()
}

/// 启动时的调试 / 回归覆盖（环境变量）。只作用于本次进程，不写入用户配置。
///
/// | 变量 | 含义 |
/// | --- | --- |
/// | `BARDESK_LAYOUT=regular\|compact` | 强制布局 |
/// | `BARDESK_SIZE=WxH` | 离屏渲染（BARDESK_RENDER_PNG）的画布尺寸 |
/// | `BARDESK_SCALE_FACTOR=1.0` | 缩放 |
/// | `BARDESK_BACKGROUND` / `BARDESK_SKIN=dial\|matrix` | 背景 / 皮肤 |
/// | `BARDESK_WIDGETS=clock,cpu,gpu,…` | 组件与顺序 |
/// | `BARDESK_PRESET=lite4\|classic5\|dev6\|wide4x2` | 布局预设 |
/// | `BARDESK_GRID_COLS` / `BARDESK_GRID_ROWS` | 手动行列（0 = 自动） |
/// | `BARDESK_CANVAS=1920x480@bottom+0+0` | 自定义画布（`WxH@锚点+X+Y`，锚点可省略） |
/// | `BARDESK_BATTERY=0\|1` | 模拟台式机 / 笔记本电池能力 |
/// | `BARDESK_THERMAL_ZONES=off` | 分区温控不用 CPU-P / CPU-E / GPU 这套名字，强制显示原始传感器家族名（回归对比用） |
/// | `BARDESK_PREVIEW_DATA=1` | 注入固定样例数据（含电池充电模拟态） |
/// | `BARDESK_PREVIEW_POWER=pluggedIn\|charging\|onBattery\|full` | 仅改变预览快照的电源状态 |
/// | `BARDESK_QUOTA_SOURCES=codex,traeX,kimi` | 隔离样例的来源顺序，配合额度预览和宽度选项核对双格翻页 |
/// | `BARDESK_QUOTA_PREVIEW=kimi` / `BARDESK_QUOTA_STATE=ready\|loading\|retry` | 隔离样例额度；须同时指定预览数据和独立设置域，不读取账号 |
/// | `BARDESK_QUOTA_SPAN=1\|2` / `BARDESK_QUOTA_STACKED=1` | 样例额度宽度与上下排列 |
/// | `BARDESK_PREVIEW_TIME=11:33` | 仅预览数据固定 HH:mm，便于核对时钟排版；不改系统时间 |
/// | `BARDESK_LANG=en\|zhHans` | 界面语言 |
/// | `BARDESK_SCREEN=0\|main` | 直接绑定目标屏，不弹选屏面板、不写入绑定 |
/// | `BARDESK_WALLPAPER_KIND=still\|dynamic` / `BARDESK_DYNAMIC_WALLPAPER=aurora\|cosmos\|corona\|ocean\|mist\|koi\|drive\|prism\|dune\|beacon` | 壁纸类型与动态场景 |
/// | `BARDESK_MOTION=still\|subtle\|shader\|video` | 背景动效档位（不写入设置） |
/// | `BARDESK_MOTION_SPEED=2` / `BARDESK_DIMMING=0.8` | 动效流速 / 暗化遮罩强度 |
/// | `BARDESK_SLIDESHOW=off\|15m\|30m\|1h\|custom\|wake` | 轮播间隔 |
/// | `BARDESK_SLIDESHOW_SECONDS=10` / `BARDESK_SLIDESHOW_ORDER=sequential\|shuffle` | 自定义轮播秒数与顺序 |
/// | `BARDESK_TRANSITION_SECONDS=3` | 静态图库的淡化秒数（0–10，0 为立即切换，不写入设置） |
/// | `BARDESK_VIDEO=/path/clip.mp4` | 视频背景的源文件（不写入设置） |
/// | `BARDESK_CUSTOM_IMAGE=/path/photo.jpg` | 自定义图片背景的源文件（不写入设置） |
/// | `BARDESK_THEME_SWITCH_AT=2,4` | 启动后第 N 秒切到轮播序列的下一张（自截交叉淡化用） |
/// | `BARDESK_MOTION_PARTS=bands,glow,motes` | 轻量动态只建指定的图层（逐层核对用） |
/// | 以下 `BARDESK_UPDATE_*` 只用于演练更新流程（须运行打包后的 .app） | |
/// | `BARDESK_UPDATE_API_URL=http://…/releases.json` | 替换发布目录接口地址；兼容单条演练响应 |
/// | `BARDESK_UPDATE_FEED_URL=http://…/feed.json` | 指定 API 失败时的备用目录；覆盖 API 地址时默认不使用线上备用源，空值禁用备用源 |
/// | `BARDESK_UPDATE_NOW=1` | 启动 1 秒后就检查（正式流程是 10 秒） |
/// | `BARDESK_UPDATE_MANUAL=1` | 启动 1 秒后经手动入口检查并展示结果 |
/// | `BARDESK_UPDATE_RESULT_CAPTURE_DIR=/path` | 只对真实可见的更新窗口自截各检查状态，不自动开窗 |
/// | `BARDESK_UPDATE_AUTO_INSTALL=1` | 发现更新后自动下载安装 |
/// | `BARDESK_UPDATE_SHOW_WINDOW=1`（`BARDESK_UPDATE_WINDOW_CAPTURE=/path.png`） | 发现更新后打开更新窗口并自截 |
/// | `BARDESK_UPDATE_FAULT=swap\|post-swap` | 让替换脚本在换包步骤注入失败，演练回滚 |
/// | `BARDESK_UPDATE_REOPEN=exec` | 替换脚本直接运行新版的可执行文件（继承调试环境），而不是 `open` |
/// | `BARDESK_UPDATE_REPEAT=3` | 把自动检查的间隔缩成 3 秒（验证定时检查断网时提示不丢） |
/// | `BARDESK_DEFAULTS_SUITE=name` | 使用独立的 UserDefaults 套件，调试运行不读写用户真实设置 |
/// | `BARDESK_APP_VERSION=0.2.0` | 顶栏的版本标签按它显示（直接运行构建产物时读不到 App 包里的版本号） |
/// | `BARDESK_PINNED=0\|1` | 本次运行的置顶状态（不写入设置） |
/// | `BARDESK_UNLOCKED=1` | 以「临时解锁」态启动（露出拖动 / 锁定操作条），仅配合 `BARDESK_SCREEN` |
/// | `BARDESK_METRICS_PROBE=1\|2` | 无界面采集验收：为宽屏全量组件采样后写日志退出；`=2` 时中途切到经典 5 格，验证停用组件即停采样 |
/// | `BARDESK_EXIT_AFTER=10` | 到点自动退出（配合自截，避免调试实例常驻） |
/// | `BARDESK_L10N_PROBE=1`（`BARDESK_L10N_PROBE_DIR=/dir`） | 同一进程内中 → 英 → 中切换，打印菜单标题并截窗；须配合 `BARDESK_DEFAULTS_SUITE` |
/// | `BARDESK_FRAME_CAPTURE_DIR=/dir`（`BARDESK_FRAME_CAPTURE_COUNT=33`、`BARDESK_FRAME_CAPTURE_FPS=4`） | 从启动 1 秒后开始按指定帧率自截真实窗口，用于核对背景确实在动 |
/// | `BARDESK_MOTION_DIAGNOSTICS=1` | 每秒记录 Metal 绘制次数、场景时钟和窗口可见性，不自动截图 |
/// | `BARDESK_MISSING_SCREEN_PROBE_DIR=/dir` | 隔离设置下记录已记住但未连接屏幕的启动状态 |
/// | `BARDESK_PROBE_MANUAL_SHOW=1` | 仅配合缺屏启动探针，执行显示菜单并核对回退主屏及自定义画布 |
/// | `BARDESK_SCREEN_LIFECYCLE_PROBE_DIR=/dir` | 隔离设置下模拟清单拔插并核对真实窗口、选屏层级和菜单；不改系统显示器与登录项 |
/// | `BARDESK_ABOUT_CAPTURE=/path.png` | 打开 About 窗口并自截版本信息 |
/// | `BARDESK_STATUS_MENU_CAPTURE_DIR=/dir` | 每次实际点击图标后自截图标与菜单，并自动收起菜单 |
/// | `BARDESK_SELF_CAPTURE=/path.png` | 启动后自截真实窗口（`BARDESK_CAPTURE_DELAY` 秒后，默认 3；状态栏图标自截 `BARDESK_STATUS_ICON_CAPTURE` 也按这个延迟） |
/// | `BARDESK_PREFS_CAPTURE=/path.png`（`BARDESK_PREFS_TAB=widgets\|canvas\|general`，`BARDESK_PREFS_SCROLL=bottom`） | 自截偏好设置页 |
struct LaunchOverrides {
    let layout: LayoutMode?
    let scale: Double?
    let background: String?
    let skin: Skin?
    let widgets: [WidgetID]?
    let preset: LayoutPreset?
    let columns: Int?
    let rows: Int?
    let canvas: CanvasConfig?
    let hasBattery: Bool?
    let previewData: Bool
    /// `BARDESK_METRICS_PROBE=1`：无界面采集验收（不贴屏、不建菜单栏，采样后写日志退出）
    let metricsProbe: Bool
    /// `BARDESK_SCREEN=0`（或 `main`）：直接绑定第 N 块屏 / 主屏，不弹选屏面板，也不写入绑定
    let screen: String?
    /// `BARDESK_PINNED=0|1`：本次运行的置顶状态（不写入设置）
    let pinned: Bool?
    let networkPreference: NetworkDisplayPreference?
    /// 背景引擎覆盖：动效档位 / 流速 / 暗化 / 轮播间隔 / 视频源 / 到点切换主题的秒数
    let wallpaperKind: WallpaperKind?
    let dynamicWallpaper: DynamicWallpaper?
    let motion: BackgroundMotion?
    let motionSpeed: Double?
    let dimming: Double?
    let slideshowInterval: SlideshowInterval?
    let slideshowOrder: SlideshowOrder?
    let slideshowSeconds: Double?
    let transitionSeconds: Double?
    let video: VideoBackdropSource?
    let customImage: CustomImageSource?
    let themeSwitchAt: [Double]

    static let current = LaunchOverrides(environment: ProcessInfo.processInfo.environment)

    init(environment env: [String: String]) {
        layout = env["BARDESK_LAYOUT"].flatMap { $0 == "regular" ? .regular : ($0 == "compact" ? .compact : nil) }
        scale = env["BARDESK_SCALE_FACTOR"].flatMap(Double.init)
        background = env["BARDESK_BACKGROUND"] ?? env["BARDESK_THEME"]
        skin = env["BARDESK_SKIN"].flatMap(Skin.init(rawValue:))
        preset = env["BARDESK_PRESET"].flatMap(LayoutPreset.init(rawValue:))
        if let raw = env["BARDESK_WIDGETS"] {
            var seen = Set<WidgetID>()
            let list = raw.split(separator: ",").compactMap { WidgetID(rawValue: $0.trimmingCharacters(in: .whitespaces)) }
            widgets = list.filter { seen.insert($0).inserted }
        } else {
            widgets = nil
        }
        columns = env["BARDESK_GRID_COLS"].flatMap(Int.init).map { max(0, min(12, $0)) }
        rows = env["BARDESK_GRID_ROWS"].flatMap(Int.init).map { max(0, min(6, $0)) }
        canvas = Self.parseCanvas(env["BARDESK_CANVAS"])
        hasBattery = env["BARDESK_BATTERY"].flatMap { $0 == "0" ? false : ($0 == "1" ? true : nil) }
        previewData = env["BARDESK_PREVIEW_DATA"] == "1"
        metricsProbe = (env["BARDESK_METRICS_PROBE"] ?? "") != "" && env["BARDESK_METRICS_PROBE"] != "0"
        screen = env["BARDESK_SCREEN"]
        pinned = env["BARDESK_PINNED"].flatMap { $0 == "0" ? false : ($0 == "1" ? true : nil) }
        if env["BARDESK_NET_MODE"] == "status" {
            networkPreference = .statusOnly
        } else if env["BARDESK_NET_MODE"] == "traffic" {
            networkPreference = .auto
        } else {
            networkPreference = nil
        }
        wallpaperKind = env["BARDESK_WALLPAPER_KIND"].flatMap(WallpaperKind.init(rawValue:))
        dynamicWallpaper = env["BARDESK_DYNAMIC_WALLPAPER"].flatMap { DynamicWallpaper.resolve($0) ?? DynamicWallpaper.resolve("dynamic-" + $0) }
        motion = env["BARDESK_MOTION"].flatMap(BackgroundMotion.init(rawValue:))
        motionSpeed = env["BARDESK_MOTION_SPEED"].flatMap(Double.init)
        dimming = env["BARDESK_DIMMING"].flatMap(Double.init)
        slideshowInterval = Self.parseSlideshow(env["BARDESK_SLIDESHOW"])
        slideshowOrder = env["BARDESK_SLIDESHOW_ORDER"].flatMap(SlideshowOrder.init(rawValue:))
        slideshowSeconds = env["BARDESK_SLIDESHOW_SECONDS"].flatMap(Double.init).map(SlideshowConfig.clampedSeconds)
        transitionSeconds = env["BARDESK_TRANSITION_SECONDS"].flatMap(Double.init).map(SlideshowConfig.clampedTransitionSeconds)
        if let raw = env["BARDESK_VIDEO"], !raw.isEmpty {
            video = VideoBackdropSource.make(url: URL(fileURLWithPath: raw))
        } else {
            video = nil
        }
        if let raw = env["BARDESK_CUSTOM_IMAGE"], !raw.isEmpty {
            customImage = LocalFileReference.make(url: URL(fileURLWithPath: raw))
        } else {
            customImage = nil
        }
        themeSwitchAt = (env["BARDESK_THEME_SWITCH_AT"] ?? "")
            .split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }.filter { $0.isFinite && $0 > 0 }.sorted()
    }

    /// `off | 15m | 30m | 1h | custom | wake`
    static func parseSlideshow(_ raw: String?) -> SlideshowInterval? {
        switch raw?.lowercased() {
        case "off": return .off
        case "15m": return .minutes15
        case "30m": return .minutes30
        case "1h": return .hourly
        case "custom": return .custom
        case "wake": return .onWake
        default: return nil
        }
    }

    /// `WxH[@anchor][+x+y]`，如 `1920x480@bottom+0+0`、`960x540@bottomRight+10-20`
    static func parseCanvas(_ raw: String?) -> CanvasConfig? {
        guard let raw else { return nil }
        // 依次捕获：宽、高、锚点（可省略）、带符号的 X / Y 偏移（可省略）
        let pattern = #"(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)(?:@([A-Za-z]*)(?:([+-]\d+)([+-]\d+)?)?)?"#
        guard let regex = try? NSRegularExpression(pattern: "^" + pattern + "$"),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let width = Double(raw[Range(match.range(at: 1), in: raw)!]),
              let height = Double(raw[Range(match.range(at: 2), in: raw)!]) else {
            return nil
        }
        func group(_ index: Int) -> String? {
            let range = match.range(at: index)
            guard range.location != NSNotFound, let swiftRange = Range(range, in: raw) else { return nil }
            return String(raw[swiftRange])
        }
        var config = CanvasConfig()
        config.mode = .custom
        config.width = width
        config.height = height
        if let anchor = group(3).flatMap(parseAnchor) {
            config.anchor = anchor
        }
        if let offsetX = group(4).flatMap(Double.init) {
            config.offsetX = offsetX
        }
        if let offsetY = group(5).flatMap(Double.init) {
            config.offsetY = offsetY
        }
        return config.clamped()
    }

    static func parseAnchor(_ raw: String) -> CanvasAnchor? {
        switch raw.lowercased() {
        case "topleft": return .topLeft
        case "top": return .top
        case "topright": return .topRight
        case "left": return .left
        case "center", "": return .center
        case "right": return .right
        case "bottomleft": return .bottomLeft
        case "bottom": return .bottom
        case "bottomright": return .bottomRight
        default: return nil
        }
    }

    static func parseSize(_ raw: String) -> CGSize? {
        let parts = raw.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return nil }
        return CGSize(width: parts[0], height: parts[1])
    }
}

extension DisplayProfile {
    /// 叠加调试覆盖后的适配档（仅用于本次渲染，不落盘）
    func applying(_ overrides: LaunchOverrides) -> DisplayProfile {
        var next = self
        if let preset = overrides.preset {
            next.enabledWidgets = preset.widgets
            next.widgetOrder = []
            next.widgetSpans = [:]
            next.preset = preset
            next.customLayout = false
        }
        if let widgets = overrides.widgets {
            next.enabledWidgets = widgets
            next.widgetOrder = []
            next.preset = nil
            next.customLayout = true
        }
        if let columns = overrides.columns { next.gridColumns = columns }
        if let rows = overrides.rows { next.gridRows = rows }
        if let canvas = overrides.canvas { next.canvas = canvas }
        if let layout = overrides.layout { next.layout = layout }
        if let scale = overrides.scale { next.scale = scale }
        if let background = overrides.background {
            next.background = background
            if overrides.wallpaperKind == nil { next.wallpaperKind = .still }
        }
        if let kind = overrides.wallpaperKind { next.wallpaperKind = kind }
        if let scene = overrides.dynamicWallpaper { next.dynamicWallpaper = scene; next.wallpaperKind = .dynamic }
        if let skin = overrides.skin { next.skin = skin }
        if let motion = overrides.motion {
            next.backgroundMotion = motion
            if overrides.wallpaperKind == nil && overrides.dynamicWallpaper == nil && overrides.background == nil {
                next.wallpaperKind = motion == .still ? .still : .dynamic
            }
        }
        if let speed = overrides.motionSpeed { next.motionSpeed = DisplayProfile.clamp(speed, fallback: 1.0, to: 0.25...3.0) }
        if let dimming = overrides.dimming { next.backgroundDimming = DisplayProfile.clamp(dimming, fallback: 1.0, to: 0.5...1.6) }
        if let interval = overrides.slideshowInterval { next.slideshow.interval = interval; next.dynamicSlideshow.interval = interval }
        if let order = overrides.slideshowOrder { next.slideshow.order = order; next.dynamicSlideshow.order = order }
        if let seconds = overrides.slideshowSeconds { next.slideshow.customSeconds = seconds; next.dynamicSlideshow.customSeconds = seconds }
        if let seconds = overrides.transitionSeconds { next.slideshow.transitionSeconds = seconds }
        if let video = overrides.video { next.videoSource = video; next.wallpaperKind = .dynamic; next.backgroundMotion = .video }
        if let image = overrides.customImage { next.customImage = image }
        if QuotaPreview.context() != nil,
           let span = ProcessInfo.processInfo.environment["BARDESK_QUOTA_SPAN"].flatMap(Int.init), (1...2).contains(span) {
            next.widgetSpans[.aiQuota] = span
        }
        return next
    }
}

/// 固定样例数据：供离屏渲染与自截回归使用，数值取自 v0.2.0 设计稿
enum PreviewData {
    static func language(environment env: [String: String] = ProcessInfo.processInfo.environment) -> ResolvedLanguage {
        env["BARDESK_LANG"] == "en" ? .en : .zhHans
    }

    static func snapshot(hasBattery: Bool = true, environment env: [String: String] = ProcessInfo.processInfo.environment) -> MetricsSnapshot {
        var s = MetricsSnapshot()
        s.cpuTotal = 0.38
        s.perCore = [0.18, 0.21, 0.31, 0.27, 0.29, 0.39, 0.73, 0.62, 0.59, 0.32, 0.25, 0.30, 0.69, 0.35, 0.36, 0.22]
        s.memoryUsedGB = 28
        s.memoryTotalGB = 48
        s.diskUsedGB = 780
        s.diskTotalGB = 1000
        s.diskName = "Macintosh HD"

        s.networkState = env["BARDESK_NET_STATE"].flatMap(NetworkState.parseSimulated) ?? .connected(.wired)
        s.networkInterface = s.networkState == .connected(.wired) ? "en0" : (s.networkState == .connected(.wifi) ? "en1" : nil)
        s.netDownBytesPerSec = 12_850_000   // 12.3 MB/s
        s.netUpBytesPerSec = 3_450_000      // 3.3 MB/s
        s.netDownHistory = [
            1.4, 2.2, 3.8, 5.1, 4.4, 6.2, 8.9, 10.2, 7.6, 5.4,
            4.8, 7.1, 11.4, 14.2, 13.5, 9.8, 6.4, 5.2, 8.1, 11.9,
            15.6, 14.8, 12.1, 10.4, 9.2, 11.5, 13.8, 12.6, 11.9, 12.3,
        ].map { $0 * 1_048_576 }
        s.netUpHistory = [
            0.8, 0.9, 1.1, 1.4, 1.2, 1.6, 2.1, 2.4, 1.9, 1.5,
            1.3, 1.7, 2.6, 3.1, 2.9, 2.2, 1.6, 1.5, 2.1, 2.8,
            3.9, 3.6, 3.1, 2.7, 2.5, 2.9, 3.4, 3.2, 3.1, 3.3,
        ].map { $0 * 1_048_576 }
        s.inboundCounterStalled = (env["BARDESK_NET_STALLED"] == "1")

        s.gpu.isAvailable = true
        s.gpu.devicePercent = 64
        s.gpu.rendererPercent = 64
        s.gpu.tilerPercent = 24
        s.gpu.vramInUseBytes = 4.8 * 1_073_741_824
        s.gpu.vramAllocatedBytes = 5.6 * 1_073_741_824

        s.battery.isAvailable = true
        s.battery.hasBattery = hasBattery
        s.battery.isOnAC = true
        if hasBattery {
            s.battery.percent = 84
            s.battery.isCharging = true
            s.battery.minutesRemaining = 38
            s.battery.watts = 42
            s.battery.healthPercent = 96
            s.battery.cycleCount = 87
            switch env["BARDESK_PREVIEW_POWER"] {
            case "pluggedIn", "full":
                s.battery.isCharging = false
                s.battery.isFull = env["BARDESK_PREVIEW_POWER"] == "full"
                s.battery.percent = s.battery.isFull ? 100 : 80
                s.battery.minutesRemaining = nil
                s.battery.watts = nil
            case "onBattery":
                s.battery.isOnAC = false
                s.battery.isCharging = false
                s.battery.percent = 66
                s.battery.minutesRemaining = 211
                s.battery.watts = 16
            default: break
            }
        }

        s.thermal.source = .hid
        s.thermal.pressure = .nominal
        s.thermal.sensorCount = 24
        s.thermal.socCelsius = 58
        s.thermal.socPeakCelsius = 64
        s.thermal.channels = [
            // 与分区名对得上时的顺序一致：CPU-P、CPU-E、GPU、PMU、SSD
            ThermalChannel(id: "CPU-P", celsius: 64),
            ThermalChannel(id: "CPU-E", celsius: 61),
            ThermalChannel(id: "GPU", celsius: 52),
            ThermalChannel(id: "PMU", celsius: 49),
            ThermalChannel(id: "SSD", celsius: 46),
        ]

        let trend: [Double] = [14, 15, 18, 22, 19, 25, 31, 29, 24, 21, 23, 27, 34, 38, 35, 30, 26, 24, 28, 32, 30, 27, 25, 29, 31, 28, 27, 29, 28, 28.4]
        s.power.watts = 28.4
        s.power.history = trend
        s.power.peak30s = 38

        s.fan.isAvailable = true
        s.fan.hasFan = true
        s.fan.rpm = [1650]
        s.fan.minRpm = [1000]
        s.fan.maxRpm = [4900]

        s.date = Date()
        // 固定示例时刻仅用于原生 / 离屏截图，真实采样与系统时钟不读取这个覆盖值。
        if let text = env["BARDESK_PREVIEW_TIME"] {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false)
            if parts.count == 2, parts.allSatisfy({ $0.count == 2 && $0.utf8.allSatisfy { (48...57).contains($0) } }),
               let hour = Int(parts[0]), let minute = Int(parts[1]), (0...23).contains(hour), (0...59).contains(minute),
               let date = Calendar.autoupdatingCurrent.date(bySettingHour: hour, minute: minute, second: 0, of: s.date) {
                s.date = date
            }
        }
        return s
    }
}

/// 只在独立的设置自截中模拟四块屏，实际离席窗口始终覆盖真实屏幕。
enum AwayFixture {
    static let displays: [DashboardDisplay]? = {
        let env = ProcessInfo.processInfo.environment
        guard env["BARDESK_AWAY_FIXTURE"] == "4", env["BARDESK_PREFS_TAB"] == "away",
              env["BARDESK_DEFAULTS_SUITE"]?.hasPrefix("bardesk.tests.") == true,
              env["BARDESK_PREFS_CAPTURE"] != nil, env["BARDESK_PREVIEW_DATA"] == "1",
              env["BARDESK_SCREEN"] != nil, env["BARDESK_EXIT_AFTER"] != nil else { return nil }
        let frames = [CGRect(x: -1512, y: 0, width: 1512, height: 982),
                      CGRect(x: 0, y: 0, width: 2560, height: 1440),
                      CGRect(x: 2560, y: -480, width: 1440, height: 2560),
                      CGRect(x: 320, y: -480, width: 1920, height: 480)]
        return frames.enumerated().map { index, frame in
            DashboardDisplay(identity: .init(displayID: UInt32(index + 1), uuid: "test-\(index)"), frame: frame)
        }
    }()

    @MainActor static func configure() {
        guard let displays else { return }
        let store = AwayStore.shared
        store.reconcile(displays)
        var clock = AwayConfiguration()
        clock.mode = .clock
        store.save(clock, for: displays[1].identity)
        let connections = DisplayProfileStore.shared.quotaConnections
        connections.connect(.codex)
        connections.saveSelection(QuotaPreferences(sources: [.codex]))
        var strip = AwayConfiguration()
        strip.mode = .widgets
        strip.profile.enabledWidgets = [.cpu, .aiQuota]
        strip.profile.widgetSpans = [.cpu: 1, .aiQuota: 1]
        store.save(strip, for: displays[3].identity)
        if ProcessInfo.processInfo.environment["BARDESK_AWAY_SHEET"] == "background" {
            var profile = clock.profile
            profile.selectDynamicWallpaper(.mist)
            switch ProcessInfo.processInfo.environment["BARDESK_AWAY_ROTATION"] {
            case "still":
                profile.selectStillWallpaper(.blueHour)
                profile.slideshow = SlideshowConfig(interval: .minutes15, themes: [
                    BackgroundTheme.blueHour.id, BackgroundTheme.pineInlet.id, BackgroundTheme.teaTerraces.id,
                    BackgroundTheme.redCanyon.id
                ])
            case "dynamic":
                profile.dynamicSlideshow = SlideshowConfig(interval: .minutes30, themes: [
                    DynamicWallpaper.mist.id, DynamicWallpaper.aurora.id, DynamicWallpaper.koi.id,
                    DynamicWallpaper.ocean.id
                ], order: .shuffle)
            default: break
            }
            store.applyBackground(profile, to: nil)
        }
    }
}
