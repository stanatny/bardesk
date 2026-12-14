import AppKit
import SwiftUI

/// 设置窗单独预览一个场景，沿用仪表盘的材质与暗化曲线。预览失败只降级当前面板。
struct WallpaperPreviewSurface: View {
    let scene: DynamicWallpaper
    let speed: Double
    let regular: Bool
    let dimming: Double
    let paused: Bool
    @Binding var unavailable: Bool
    @ObservedObject private var environment = MotionEnvironment.shared

    var body: some View {
        ZStack {
            DynamicWallpaperPoster(scene: scene)
            if !unavailable {
                WallpaperPreviewRenderer(scene: scene, speed: speed, paused: paused, suspended: environment.suspended) {
                    unavailable = true
                }
            }
            BackdropView.dimOverlay(regular: regular, dimming: dimming)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WallpaperPreviewRenderer: NSViewRepresentable {
    let scene: DynamicWallpaper
    let speed: Double
    let paused: Bool
    let suspended: Bool
    let onFailure: () -> Void

    func makeNSView(context: Context) -> Host { Host(frame: .zero) }

    func updateNSView(_ host: Host, context: Context) {
        host.request = self
        host.sync()
    }

    static func dismantleNSView(_ host: Host, coordinator: ()) {
        host.request = nil
        host.releasePreview()
    }

    /// 设置窗口关闭后仍会复用，且其可见性和仪表盘无关。离开可见区域时把渲染器
    /// 从窗口移除，触发 MTKView 的停帧逻辑。滚回时复用管线和时钟，关窗才释放。
    final class Host: NSView {
        var request: WallpaperPreviewRenderer?
        private var renderer: ProceduralWallpaperMetalView?
        private var closing = false
        private static let windowEvents: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification,
        ]

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            for event in Self.windowEvents + [NSView.boundsDidChangeNotification] {
                center.removeObserver(self, name: event, object: nil)
            }
            guard let window else {
                releasePreview()
                return
            }
            closing = false
            for event in Self.windowEvents {
                center.addObserver(self, selector: #selector(visibilityChanged), name: event, object: window)
            }
            if let clip = enclosingScrollView?.contentView {
                clip.postsBoundsChangedNotifications = true
                center.addObserver(self, selector: #selector(visibilityChanged), name: NSView.boundsDidChangeNotification, object: clip)
            }
            sync()
        }

        @objc private func visibilityChanged(_ note: Notification) {
            if note.name == NSWindow.willCloseNotification {
                closing = true
                releasePreview()
                return
            }
            if note.name == NSWindow.didBecomeKeyNotification { closing = false }
            sync()
        }

        override func layout() {
            super.layout()
            sync()
        }

        override func viewDidHide() {
            super.viewDidHide()
            renderer?.removeFromSuperview()
        }

        override func viewDidUnhide() {
            super.viewDidUnhide()
            sync()
        }

        func releasePreview() {
            renderer?.removeFromSuperview()
            renderer = nil
        }

        func sync() {
            guard let request, !request.suspended, !closing, let window, window.isVisible,
                  !window.isMiniaturized, window.occlusionState.contains(.visible),
                  !isHiddenOrHasHiddenAncestor, !visibleRect.isEmpty else {
                renderer?.removeFromSuperview()
                return
            }
            if renderer == nil {
                renderer = ProceduralWallpaperMetalView(preview: true) { [weak self] reason in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.renderer != nil else { return }
                        Log.warn("wallpaper preview unavailable: \(reason)")
                        self.request?.onFailure()
                    }
                }
            }
            guard let renderer else { return }
            if renderer.frame != bounds { renderer.frame = bounds }
            renderer.update(scene: request.scene, speed: request.speed, paused: request.paused, renderingAllowed: true)
            if renderer.superview == nil { addSubview(renderer) }
        }
    }
}
