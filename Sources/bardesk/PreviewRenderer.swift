import AppKit
import SwiftUI

/// 离屏渲染：用固定样例数据渲染紧凑 / 常规布局为 PNG，用于设计回归与无屏验证
enum PreviewRenderer {
    static func sampleSnapshot() -> MetricsSnapshot {
        var s = MetricsSnapshot()
        s.cpuTotal = 0.37
        s.perCore = [0.22, 0.38, 0.55, 0.80, 0.40, 0.30, 0.48, 0.62, 0.28, 0.35, 0.44, 0.58, 0.20, 0.33, 0.50, 0.66]
        s.memoryUsedGB = 34.2
        s.memoryTotalGB = 48
        s.diskUsedGB = 793
        s.diskTotalGB = 995
        s.diskName = "Macintosh HD"
        s.networkState = ProcessInfo.processInfo.environment["BARDESK_NET_STATE"].flatMap(NetworkState.parseSimulated) ?? .connected(.wifi)
        s.date = Date()
        return s
    }

    @MainActor
    static func render(to path: String) {
        let env = ProcessInfo.processInfo.environment
        let layout: LayoutMode = env["BARDESK_LAYOUT"] == "regular" ? .regular : .compact
        let size = layout == .regular ? CGSize(width: 1728, height: 1117) : CGSize(width: 1920, height: 480)
        let metrics = MetricsService()
        metrics.usePreviewSnapshot(sampleSnapshot())
        let unit = size.height / (layout == .regular ? 40 : 24)
        let view = MetricsPage(metrics: metrics, layout: layout, unit: unit, size: size,
                               background: env["BARDESK_THEME"] ?? "nebula",
                               skin: env["BARDESK_SKIN"].flatMap(Skin.init(rawValue:)) ?? .dial)
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = env["BARDESK_SCALE"].flatMap(Double.init) ?? 1
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            NSLog("[bardesk] preview render failed")
            return
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            NSLog("[bardesk] preview written: %@ (%dx%d)", path, Int(size.width), Int(size.height))
        } catch {
            NSLog("[bardesk] preview write failed: %@", error.localizedDescription)
        }
    }
}
