import AppKit
import SwiftUI

/// 离屏渲染：用固定样例数据渲染紧凑 / 常规布局为 PNG，用于设计回归与无屏验证
enum PreviewRenderer {
    static func sampleSnapshot() -> MetricsSnapshot {
        var s = MetricsSnapshot()
        s.cpuTotal = 0.38
        s.perCore = [0.18, 0.21, 0.31, 0.27, 0.29, 0.39, 0.73, 0.62, 0.59, 0.32, 0.25, 0.30, 0.69, 0.35, 0.36, 0.22]
        s.memoryUsedGB = 22.8
        s.memoryTotalGB = 32
        s.diskUsedGB = 401
        s.diskTotalGB = 995
        s.diskName = "Macintosh HD"
        let env = ProcessInfo.processInfo.environment
        s.networkState = env["BARDESK_NET_STATE"].flatMap(NetworkState.parseSimulated) ?? .connected(.wired)
        s.networkInterface = s.networkState == .connected(.wired) ? "en0" : (s.networkState == .connected(.wifi) ? "en1" : nil)
        s.netDownBytesPerSec = 12_850_000   // 12.3 MB/s
        s.netUpBytesPerSec = 342_000        // 334 KB/s
        s.netDownHistory = [
            1.4, 2.2, 3.8, 5.1, 4.4, 6.2, 8.9, 10.2, 7.6, 5.4,
            4.8, 7.1, 11.4, 14.2, 13.5, 9.8, 6.4, 5.2, 8.1, 11.9,
            15.6, 14.8, 12.1, 10.4, 9.2, 11.5, 13.8, 12.6, 11.9, 12.3
        ].map { $0 * 1_048_576 }
        s.netUpHistory = [
            80, 95, 110, 140, 120, 160, 210, 240, 190, 150,
            130, 175, 260, 310, 290, 220, 165, 145, 210, 280,
            390, 360, 310, 275, 250, 295, 340, 320, 310, 334
        ].map { $0 * 1_024 }
        s.inboundCounterStalled = (env["BARDESK_NET_STALLED"] == "1")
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
        let userScale = env["BARDESK_SCALE_FACTOR"].flatMap(Double.init) ?? 1.0
        let unit = size.height / (layout == .regular ? 40 : 24) * CGFloat(userScale)
        let netPref: NetworkDisplayPreference = {
            if env["BARDESK_NET_MODE"] == "status" { return .statusOnly }
            if env["BARDESK_NET_MODE"] == "traffic" { return .auto }
            if env["BARDESK_NET_STATE"] != nil { return .statusOnly }
            return .auto
        }()
        let view = MetricsPage(
            metrics: metrics,
            layout: layout,
            unit: unit,
            scale: CGFloat(userScale),
            size: size,
            background: env["BARDESK_BACKGROUND"] ?? env["BARDESK_THEME"] ?? "nebula",
            skin: env["BARDESK_SKIN"].flatMap(Skin.init(rawValue:)) ?? .dial,
            networkPreference: netPref
        )
        let renderer = ImageRenderer(
            content: view
                .environment(\.bardeskStaticRender, true)
                .frame(width: size.width, height: size.height)
        )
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
