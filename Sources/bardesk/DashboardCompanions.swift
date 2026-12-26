import AppKit

struct DashboardDisplay: Equatable {
    let identity: DisplaySelectionIdentity
    var frame: NSRect
}

/// 编辑目标沿用原窗口。其余屏幕各有一个独立的全屏宿主，不改写单屏画布。
@MainActor
final class DashboardCompanions {
    private(set) var windows: [DisplaySelectionIdentity: DashboardWindow] = [:]

    func removeMissing(from connected: Set<DisplaySelectionIdentity>) {
        for identity in windows.keys where !connected.contains(identity) {
            guard let window = windows.removeValue(forKey: identity) else { continue }
            window.hide()
            window.contentView = nil
        }
    }

    func reconcile(_ screens: [DashboardDisplay], excluding anchor: DisplaySelectionIdentity?,
                   pinned: Bool, make: (DisplaySelectionIdentity) -> DashboardWindow) {
        let peers = screens.filter { $0.identity != anchor }
        removeMissing(from: Set(peers.map(\.identity)))
        for peer in peers {
            let window = windows[peer.identity] ?? make(peer.identity)
            windows[peer.identity] = window
            if window.pinned != pinned { window.pinned = pinned }
            if window.frame != peer.frame || !window.isLocked {
                window.attach(to: peer.frame, canvas: CanvasConfig())
            }
            if !window.isVisible { window.show() }
        }
    }
}

extension DisplayProfile {
    /// 全选仅临时铺满每一块屏，后续保存偏好时仍以该屏的原始适配档为准。
    func forDashboard(allDisplays: Bool) -> DisplayProfile {
        guard allDisplays else { return self }
        var result = self
        result.canvas = CanvasConfig()
        return result
    }
}
