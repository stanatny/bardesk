import AppKit
import Combine

/// 布局模式：按屏幕宽高比自动选择，也可由用户固定
enum LayoutMode: String, CaseIterable, Identifiable, Codable {
    case auto, compact, regular
    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动"
        case .compact: return "紧凑（长条屏）"
        case .regular: return "常规（标准屏）"
        }
    }
}

/// 一块屏幕的适配档：布局 / 缩放 / 背景主题
struct DisplayProfile: Codable, Equatable {
    var layout: LayoutMode = .auto
    var scale: Double = 1.0          // 0.75...2.0，1.0 = 自动
    var background: String = "nebula"

    /// 以屏幕高度为基准的基础单位（紧凑按 /24，常规按 /40），用户缩放叠加
    func baseUnit(screenHeight: CGFloat, effectiveLayout: LayoutMode) -> CGFloat {
        let divisor: CGFloat = effectiveLayout == .compact ? 24 : 40
        return screenHeight / divisor * scale
    }

    /// 解析实际生效的布局
    func resolveLayout(for screen: NSScreen) -> LayoutMode {
        if layout != .auto { return layout == .regular ? .regular : .compact }
        return DisplayProfile.autoLayout(for: screen) == .regular ? .regular : .compact
    }

    static func autoLayout(for screen: NSScreen) -> LayoutMode {
        let size = screen.frame.size
        let aspect = size.height > 0 ? size.width / size.height : 1
        return (aspect >= 2.2 || size.height < 600) ? .compact : .regular
    }
}

/// 按显示器持久化适配档
final class DisplayProfileStore {
    static let shared = DisplayProfileStore()
    private let defaults = UserDefaults.standard

    func profile(for id: CGDirectDisplayID) -> DisplayProfile {
        guard let data = defaults.data(forKey: "display.\(id)"),
              let profile = try? JSONDecoder().decode(DisplayProfile.self, from: data) else {
            return DisplayProfile()
        }
        return profile
    }

    func save(_ profile: DisplayProfile, for id: CGDirectDisplayID) {
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: "display.\(id)")
        }
    }

    // 目标屏绑定：ID 为主，名称 + 分辨率为兜底（显示器休眠/唤醒后 ID 可能变化）
    var boundDisplayID: CGDirectDisplayID? {
        get { defaults.object(forKey: "display.bound") as? CGDirectDisplayID }
        set { defaults.set(newValue, forKey: "display.bound") }
    }
    var boundName: String? {
        get { defaults.string(forKey: "display.boundName") }
        set { defaults.set(newValue, forKey: "display.boundName") }
    }
    var boundSize: NSSize? {
        get {
            guard let s = defaults.string(forKey: "display.boundSize") else { return nil }
            let parts = s.split(separator: "x").compactMap { Double($0) }
            return parts.count == 2 ? NSSize(width: parts[0], height: parts[1]) : nil
        }
        set { defaults.set(newValue.map { "\(Int($0.width))x\(Int($0.height))" }, forKey: "display.boundSize") }
    }

    func remember(_ screen: NSScreen) {
        boundDisplayID = screen.displayID
        boundName = screen.localizedName
        boundSize = screen.frame.size
    }

    /// 在当前屏幕列表里找已绑定的屏：先按 ID，找不到再按名称 + 分辨率兜底
    func resolveBound(in screens: [NSScreen]) -> NSScreen? {
        if let id = boundDisplayID, let s = screens.first(where: { $0.displayID == id }) { return s }
        if let name = boundName, let size = boundSize,
           let s = screens.first(where: { $0.localizedName == name && $0.frame.size == size }) {
            boundDisplayID = s.displayID   // 唤醒后 ID 变化：静默更新
            return s
        }
        return nil
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }
}

/// 目标屏绑定器：找到要贴附的屏幕，并在屏幕参数变化时通知重贴附
@MainActor
final class DisplayBinder: ObservableObject {
    @Published private(set) var target: NSScreen?
    @Published private(set) var screens: [NSScreen] = NSScreen.screens

    private var cancellables: Set<AnyCancellable> = []

    init() {
        // 屏幕参数变化、显示器唤醒、从睡眠恢复：都重新解析绑定并通知重贴附
        let screenParams = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
        let woke = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)
        let session = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)
        screenParams.merge(with: woke).merge(with: session)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebind() }
            .store(in: &cancellables)
    }

    /// 启动时：只使用用户已绑定的屏；找不到（首次启动或屏幕被移除）则保持 nil，由选屏面板决定
    @discardableResult
    func bindInitial() -> Bool {
        screens = NSScreen.screens
        if let screen = DisplayProfileStore.shared.resolveBound(in: screens) {
            target = screen
            DisplayProfileStore.shared.remember(screen)   // 补齐名称 + 分辨率，供唤醒后兜底匹配
            return true
        }
        target = nil
        return false
    }

    func bind(to screen: NSScreen) {
        target = screen
        DisplayProfileStore.shared.remember(screen)
    }

    /// 自动候选：宽高比 ≥ 2.2 或高度 < 600 的屏（长条屏）
    func autoCandidate() -> NSScreen? {
        screens.first { DisplayProfile.autoLayout(for: $0) == .compact && $0 != NSScreen.main }
            ?? screens.first { DisplayProfile.autoLayout(for: $0) == .compact }
    }

    /// 屏幕参数变化：已绑定的屏还在就保持；不在则置 nil（窗口隐藏，由 AppDelegate 决定是否弹选屏）
    func rebind() {
        screens = NSScreen.screens
        if let screen = DisplayProfileStore.shared.resolveBound(in: screens) {
            let changed = screen.displayID != target?.displayID
            target = screen
            if changed { NotificationCenter.default.post(name: .bardeskDisplayReattached, object: screen) }
        } else {
            target = nil
        }
    }
}

extension Notification.Name {
    /// 目标屏重新解析成功（可能是唤醒后 ID 变化），窗口需要重新贴附并置顶
    static let bardeskDisplayReattached = Notification.Name("bardesk.displayReattached")
}
