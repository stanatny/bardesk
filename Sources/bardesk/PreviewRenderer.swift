import AppKit
import SwiftUI

/// 离屏渲染：用固定样例数据把指标页渲染为 PNG，用于设计回归与无屏验证。
/// 画布尺寸、皮肤、背景、组件与布局均可由 BARDESK_* 环境变量控制（见 LaunchOverrides）。
enum PreviewRenderer {
    @MainActor
    static func render(to path: String) {
        let env = ProcessInfo.processInfo.environment
        let overrides = LaunchOverrides.current
        let layoutMode = overrides.layout ?? .compact
        let size = env["BARDESK_SIZE"].flatMap(LaunchOverrides.parseSize)
            ?? overrides.canvas.map { CGSize(width: $0.width, height: $0.height) }
            ?? (layoutMode == .regular ? CGSize(width: 1728, height: 1117) : CGSize(width: 1920, height: 480))

        let hasBattery = overrides.hasBattery ?? true
        let metrics = MetricsService()
        metrics.usePreviewCapabilities(HardwareCapabilities(hasBattery: hasBattery))
        metrics.usePreviewSnapshot(PreviewData.snapshot(hasBattery: hasBattery))

        let profile = DisplayProfile().applying(overrides)
        let layout = profile.resolveLayout(for: size)
        let widgets = profile.effectiveWidgets(layout: layout, hasBattery: hasBattery)
        let grid = GridLayoutEngine.resolve(
            widgets: widgets,
            layout: layout,
            columns: profile.gridColumns,
            rows: profile.gridRows,
            spans: profile.widgetSpans,
            canvas: size
        )
        let netPref = overrides.networkPreference ?? (env["BARDESK_NET_STATE"] != nil ? .statusOnly : .auto)
        let view = MetricsPage(
            metrics: metrics,
            layout: layout,
            unit: grid.cellUnit(canvas: size, scale: profile.scale),
            scale: CGFloat(profile.scale),
            size: size,
            background: profile.background,
            skin: profile.skin,
            networkPreference: netPref,
            grid: grid,
            backdropMotion: profile.backgroundMotion,
            wallpaperKind: profile.wallpaperKind,
            dynamicWallpaper: profile.dynamicWallpaper,
            backdropSpeed: profile.motionSpeed,
            backdropDimming: profile.backgroundDimming,
            backdropTransition: profile.slideshow.transitionSeconds,
            videoSource: profile.videoSource,
            customImage: profile.customImage,
            presetTitle: profile.preset?.title(L10nTable(lang: PreviewData.language()))
        )
        .environment(\.quotaContext, QuotaPreview.context() ?? QuotaContext())
        .environment(\.l10n, L10nTable(lang: PreviewData.language()))
        .environment(\.bardeskStaticRender, true)
        .frame(width: size.width, height: size.height)

        if env["BARDESK_DEBUG_LAYOUT"] == "1" {
            NSLog("[bardesk] preview layout size=%.0fx%.0f layout=%@ grid=%dx%d heroClock=%d density=%@ unit=%.2f placements=%@ overflow=%@",
                  size.width, size.height, String(describing: layout), grid.columns, grid.rows, grid.heroClock ? 1 : 0,
                  String(describing: grid.density), grid.cellUnit(canvas: size, scale: profile.scale),
                  grid.placements.map { "\($0.widget.rawValue)@\($0.row),\($0.column)x\($0.span)" }.joined(separator: " "),
                  grid.overflow.map(\.rawValue).joined(separator: ","))
        }
        let renderer = ImageRenderer(content: view)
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
