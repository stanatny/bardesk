import AppKit
import Combine

extension DisplayBinder {
    var awayDisplays: [DashboardDisplay] {
        if let simulated = AwayFixture.displays { return simulated }
        return screens.map { DashboardDisplay(identity: $0.selectionIdentity, frame: $0.frame) }
    }
}

/// 离席与日常显隐互不改写。离席期间即使暂时没有可用屏幕，也要保留这次返回要求。
@MainActor
final class AwayActions: ObservableObject {
    static let shared = AwayActions()

    let gate: DesktopReturnGate
    private let defaults: UserDefaults
    private static let key = "app.awayShortcut"
    let shortcuts = HotkeyService.awayPresets.map(\.label)
    var onPreview: (() -> Void)?
    var onShortcutChanged: ((Int) -> Bool)?
    @Published private(set) var active = false
    @Published private(set) var shortcutFailed = false
    private(set) var requiresVerification = false
    @Published var shortcutIndex: Int {
        didSet {
            guard shortcuts.indices.contains(shortcutIndex) else {
                shortcutIndex = oldValue
                return
            }
            defaults.set(shortcutIndex, forKey: Self.key)
            registerShortcut()
        }
    }

    init(defaults: UserDefaults = BardeskDefaults.standard, gate: DesktopReturnGate? = nil) {
        self.defaults = defaults
        self.gate = gate ?? DesktopReturnGate(defaults: defaults)
        let index = defaults.integer(forKey: Self.key)
        shortcutIndex = HotkeyService.awayPresets.indices.contains(index) ? index : 0
    }

    func registerShortcut() {
        shortcutFailed = onShortcutChanged?(shortcutIndex) == false
    }

    func setVerified(_ enabled: Bool) {
        guard !active, gate.setEnabled(enabled) else { return }
        objectWillChange.send()
    }

    func preview() {
        guard !active else { return }
        onPreview?()
    }

    @discardableResult
    func begin() -> Bool {
        guard !active, !gate.isPending else { return false }
        requiresVerification = gate.isEnabled
        active = true
        return true
    }

    func requestReturn(reason: String, failure: @escaping () -> Void, completed: @escaping () -> Void) {
        guard active else { return }
        gate.evaluate(required: requiresVerification, reason: reason, failure: failure) { [weak self] in
            guard let self, self.active else { return }
            self.active = false
            self.requiresVerification = false
            completed()
        }
    }
}
