import SwiftUI

/// 指标桌面：共用背景层 + 按皮肤分发前景。
/// 不在顶层重复订阅 metrics，避免 1 Hz 指标刷新波及静态背景层。
struct MetricsPage: View {
    let metrics: MetricsService
    let layout: LayoutMode
    /// 单元格排版基准（以画布高度为基准按行数等分）
    let unit: CGFloat
    var scale: CGFloat = 1.0
    let size: CGSize
    var background: String = "nebula"
    var skin: Skin = .dial
    var networkPreference: NetworkDisplayPreference = .auto
    /// 自由网格解析结果（列数、行数、页首时钟与各组件落位）
    var grid: GridLayout
    /// 背景引擎参数：用户选定的动效档位、流速、暗化强度与视频源。
    /// 默认静态，离屏渲染与未接入引擎的调用方得到与 v0.1.x 一致的画面。
    var backdropMotion: BackgroundMotion = .still
    var wallpaperKind: WallpaperKind = .still
    var dynamicWallpaper: DynamicWallpaper = .aurora
    var backdropSpeed: Double = 1
    var backdropDimming: Double = 1
    var backdropTransition: TimeInterval = SlideshowConfig.defaultTransitionSeconds
    var videoSource: VideoBackdropSource?
    var customImage: CustomImageSource?
    /// 当前布局预设的名称；皮肤 A 的紧凑布局把它写在顶栏（设计板 05 的「布局: 开发者 6 格」）
    var presetTitle: String?

    var body: some View {
        ZStack {
            BackdropView(
                theme: background,
                regular: layout == .regular,
                dimming: backdropDimming,
                motion: backdropMotion,
                motionSpeed: backdropSpeed,
                videoSource: videoSource,
                customImage: customImage,
                wallpaperKind: wallpaperKind,
                dynamicWallpaper: dynamicWallpaper,
                transitionSeconds: backdropTransition
            )
            .equatable()
            // 自定义布局可以全部关闭；此时只保留背景，不显示皮肤的品牌栏或页首时钟。
            if grid.heroClock || !grid.placements.isEmpty {
                foreground
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    @ViewBuilder
    private var foreground: some View {
        switch skin {
        case .dial:
            DialSkinPage(
                metrics: metrics,
                layout: layout,
                unit: unit,
                scale: scale,
                size: size,
                networkPreference: networkPreference,
                grid: grid,
                presetTitle: presetTitle,
                backgroundTheme: background,
                backdropMotion: backdropMotion,
                wallpaperKind: wallpaperKind,
                dynamicWallpaper: dynamicWallpaper
            )
        case .matrix:
            MatrixSkinPage(
                metrics: metrics,
                layout: layout,
                unit: unit,
                scale: scale,
                size: size,
                networkPreference: networkPreference,
                grid: grid
            )
        }
    }
}
