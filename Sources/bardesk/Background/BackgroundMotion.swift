import AppKit
import Combine
import IOKit.ps

/// 背景动效档位（按屏保存）：静态主题图 / 轻量动态（Core Animation）/ 着色器（Metal 24fps）/ 本地视频循环
enum BackgroundMotion: String, Codable, CaseIterable, Identifiable {
    case still
    case subtle
    case shader
    case video

    var id: String { rawValue }
}

/// 定时轮播间隔：关闭 / 15 分钟 / 30 分钟 / 1 小时 / 每次唤醒
enum SlideshowInterval: String, Codable, CaseIterable, Identifiable {
    case off
    case minutes15
    case minutes30
    case hourly
    case onWake

    var id: String { rawValue }

    /// 定时间隔（秒）；关闭与「每次唤醒」不使用计时器
    var seconds: TimeInterval? {
        switch self {
        case .off, .onWake: return nil
        case .minutes15: return 15 * 60
        case .minutes30: return 30 * 60
        case .hourly: return 60 * 60
        }
    }
}

/// 轮播配置（按屏保存）：间隔与参与轮播的主题子集（空 = 全部主题图）
struct SlideshowConfig: Codable, Equatable {
    var interval: SlideshowInterval = .off
    var themes: [String] = []
}

/// 本地文件的持久化引用：安全范围书签 + 用于界面显示的文件名。
/// 视频背景与自定义图片背景共用这一种记录。
struct LocalFileReference: Codable, Equatable {
    var bookmark: Data
    var fileName: String

    private enum CodingKeys: String, CodingKey {
        case bookmark, fileName
    }

    init(bookmark: Data, fileName: String) {
        self.bookmark = bookmark
        self.fileName = fileName
    }

    /// 逐字段容错解码；书签缺失或损坏时视为没有视频（整条记录丢弃）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookmark = (try? c.decodeIfPresent(Data.self, forKey: .bookmark)) ?? Data()
        fileName = (try? c.decodeIfPresent(String.self, forKey: .fileName)) ?? ""
        guard !bookmark.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .bookmark, in: c, debugDescription: "empty bookmark")
        }
    }

    /// 由用户选中的文件生成记录；书签创建失败时返回 nil
    static func make(url: URL) -> VideoBackdropSource? {
        guard let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return nil
        }
        return VideoBackdropSource(bookmark: data, fileName: url.lastPathComponent)
    }

    /// 解析出可访问的文件地址；书签损坏时返回空路径
    func resolveURL() -> URL {
        var stale = false
        return (try? URL(
            resolvingBookmarkData: bookmark, options: [.withoutUI, .withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale
        )) ?? URL(fileURLWithPath: "")
    }
}

typealias VideoBackdropSource = LocalFileReference
typealias CustomImageSource = LocalFileReference

/// 背景引擎的运行状态：着色器是否可用、视频最近一次为何无法播放。
/// 偏好设置的背景页据此说明「为什么现在看到的档位和我选的不一样」。
@MainActor
final class BackgroundEngineStatus: ObservableObject {
    static let shared = BackgroundEngineStatus()

    struct Failure: Equatable {
        let fileName: String
        let reason: String
    }

    /// 着色器不可用的原因（无 Metal 设备或编译失败），本次进程内记住
    @Published private(set) var shaderUnavailableReason: String?
    /// 视频最近一次无法播放的原因；重新载入视频时清空
    @Published private(set) var videoFailure: Failure?

    var shaderUnavailable: Bool { shaderUnavailableReason != nil }

    func markShaderUnavailable(_ reason: String) {
        guard shaderUnavailableReason == nil else { return }
        shaderUnavailableReason = reason
    }

    func clearVideoFailure() {
        if videoFailure != nil { videoFailure = nil }
    }

    func reportVideoFailure(fileName: String, reason: String) {
        videoFailure = Failure(fileName: fileName, reason: reason)
    }

}

/// 背景引擎的纯规则：档位降级、轮播序列与电量判定（可在单元测试里直接验证）
enum BackgroundPolicy {
    /// 电池电量低于该百分比且未接电源时，按低电量处理
    static let lowBatteryThresholdPercent = 20

    /// 环境约束下实际生效的档位。
    /// 低电量模式 / 电池电量低：着色器与视频降到轻量动态，轻量动态降到静态；
    /// 系统开启「减弱动态效果」：程序化动效（轻量动态、着色器）降到静态，用户导入的视频保留。
    static func effectiveMotion(requested: BackgroundMotion, lowPower: Bool, reduceMotion: Bool) -> BackgroundMotion {
        var motion = requested
        if lowPower {
            switch motion {
            case .shader, .video: motion = .subtle
            case .subtle: motion = .still
            case .still: break
            }
        }
        if reduceMotion && motion != .video {
            motion = .still
        }
        return motion
    }

    /// 电量判定：接着电源、没有电池或电量充足都不算低电量
    static func isLowBattery(capacity: Int, maxCapacity: Int, onBattery: Bool, threshold: Int = lowBatteryThresholdPercent) -> Bool {
        guard onBattery, maxCapacity > 0 else { return false }
        return capacity * 100 / maxCapacity <= threshold
    }

    /// 轮播序列：用户勾选的子集去掉素色、未知值与重复项，按内置顺序排列；为空时取全部主题图
    static func carouselThemes(selected: [String]) -> [BackgroundTheme] {
        let picked = Set(selected)
        let wanted = picked.isEmpty ? BackgroundTheme.imageThemes : BackgroundTheme.imageThemes.filter { picked.contains($0.rawValue) }
        return wanted
    }

    /// 序列里的下一张：当前主题不在序列中时从第一张开始；序列为空时保持不变
    static func nextTheme(after current: BackgroundTheme, in sequence: [BackgroundTheme]) -> BackgroundTheme {
        guard !sequence.isEmpty else { return current }
        guard let index = sequence.firstIndex(of: current) else { return sequence[0] }
        return sequence[(index + 1) % sequence.count]
    }
}

/// 动效运行环境：窗口是否可见、系统是否挂起（睡眠 / 锁屏 / 屏幕关闭）、是否低电量、是否要求减弱动态效果。
/// 只在这几个布尔值翻转时发布变化，背景层据此暂停或恢复渲染；指标每秒刷新不会经过这里。
@MainActor
final class MotionEnvironment: ObservableObject {
    static let shared = MotionEnvironment()

    @Published private(set) var windowVisible = true
    @Published private(set) var suspended = false
    @Published private(set) var lowPower = false
    @Published private(set) var reduceMotion: Bool

    /// 当前是否应该渲染动效
    var renderingAllowed: Bool { windowVisible && !suspended }

    private var suspendReasons = Set<String>()
    private var batteryTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    private init() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        observeSystem()
        refreshBatteryState()
    }

    func setWindowVisible(_ visible: Bool) {
        guard windowVisible != visible else { return }
        windowVisible = visible
        Log.info("motion environment window visible=\(visible)")
    }

    /// 读取电池状态；有内置电池时保持每分钟检查一次
    func refreshBatteryState() {
        let onBattery = Self.isOnBattery()
        let batteryLow = onBattery && (Self.batteryPercent() ?? 100) <= BackgroundPolicy.lowBatteryThresholdPercent
        let lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        let next = batteryLow || lowPowerMode
        if next != lowPower {
            lowPower = next
            Log.info("motion environment low power=\(next) (batteryLow=\(batteryLow) lowPowerMode=\(lowPowerMode))")
        }
        scheduleBatteryChecks(active: onBattery)
    }

    private func scheduleBatteryChecks(active: Bool) {
        batteryTimer?.invalidate()
        batteryTimer = nil
        guard active else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBatteryState() }
        }
        RunLoop.main.add(timer, forMode: .common)
        batteryTimer = timer
    }

    private func suspend(_ reason: String, _ on: Bool) {
        if on {
            suspendReasons.insert(reason)
        } else {
            suspendReasons.remove(reason)
        }
        let next = !suspendReasons.isEmpty
        if next != suspended {
            suspended = next
            Log.info("motion environment suspended=\(next) reason=\(reason)")
        }
    }

    private func observeSystem() {
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.willSleepNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.suspend("sleep", true) }
            .store(in: &cancellables)
        center.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.suspend("sleep", false)
                self?.refreshBatteryState()
            }
            .store(in: &cancellables)
        center.publisher(for: NSWorkspace.screensDidSleepNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.suspend("screen", true) }
            .store(in: &cancellables)
        center.publisher(for: NSWorkspace.screensDidWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.suspend("screen", false) }
            .store(in: &cancellables)
        center.publisher(for: NSWorkspace.sessionDidResignActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.suspend("session", true) }
            .store(in: &cancellables)
        center.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.suspend("session", false) }
            .store(in: &cancellables)
        center.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let next = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                if next != self.reduceMotion {
                    self.reduceMotion = next
                    Log.info("motion environment reduce motion=\(next)")
                }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: Notification.Name("NSProcessInfoPowerStateDidChange"))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshBatteryState() }
            .store(in: &cancellables)
    }

    // MARK: - IOPowerSources

    /// 是否正由内置电池供电（接着电源或没有电池时为 false）
    nonisolated static func isOnBattery() -> Bool {
        for desc in internalBatteryDescriptions() {
            return (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSBatteryPowerValue
        }
        return false
    }

    /// 内置电池的电量百分比（0...100）；没有电池时为 nil
    nonisolated static func batteryPercent() -> Int? {
        for desc in internalBatteryDescriptions() {
            let maxCapacity = (desc[kIOPSMaxCapacityKey] as? Int) ?? 100
            let current = (desc[kIOPSCurrentCapacityKey] as? Int) ?? 0
            return maxCapacity > 0 ? min(100, current * 100 / maxCapacity) : nil
        }
        return nil
    }

    private nonisolated static func internalBatteryDescriptions() -> [[String: Any]] {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return []
        }
        return sources.compactMap { source in
            guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { return nil }
            return desc
        }
    }
}
