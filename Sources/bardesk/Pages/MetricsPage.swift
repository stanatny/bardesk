import SwiftUI

/// 背景层：素色或主题图（按 cover 铺满 + 暗色遮罩，保留色相）。
/// 同步读取内存缓存，避免每秒重复解码，且在离屏 ImageRenderer 截图模式下也能即时出图。
struct BackdropView: View, Equatable {
    let theme: String
    var regular: Bool = false

    var body: some View {
        ZStack {
            BackdropView.solidBackground
            if let image = BackdropView.load(theme, regular: regular) {
                GeometryReader { geo in
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .overlay(
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(regular ? 0.44 : 0.40),
                                    Color.black.opacity(regular ? 0.34 : 0.30),
                                    Color.black.opacity(regular ? 0.46 : 0.42),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
        }
        .ignoresSafeArea()
    }

    static var solidBackground: some View {
        LinearGradient(
            colors: [
                Color(red: 0.085, green: 0.095, blue: 0.088),
                Color(red: 0.055, green: 0.060, blue: 0.058),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private static var cache: [String: NSImage] = [:]

    /// 资源查找：素色直接返回 nil；常规尺寸缺失时优先裁切同主题长条图，再回退 Nebula / 任一主题
    static func load(_ theme: String, regular: Bool) -> NSImage? {
        if theme == BackgroundTheme.solid.rawValue { return nil }
        let key = "\(theme)|\(regular)"
        if let cached = cache[key] { return cached }
        let wanted = regular ? ["-1920x1088", "-1920x480"] : ["-1920x480"]
        var names = wanted.map { theme + $0 }
        names += ["nebula-1920x1088", "nebula-1920x480", "aurora-soft-1920x480"]
        names += BackgroundTheme.allCases.filter { $0 != .solid }.flatMap { ["\($0.rawValue)-1920x1088", "\($0.rawValue)-1920x480"] }
        for name in names {
            if let url = Resources.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) {
                cache[key] = image
                return image
            }
        }
        Log.warn("background resource not found, using solid fallback")
        return nil
    }
}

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

    var body: some View {
        ZStack {
            BackdropView(theme: background, regular: layout == .regular)
                .equatable()
            switch skin {
            case .dial:
                DialSkinPage(
                    metrics: metrics,
                    layout: layout,
                    unit: unit,
                    scale: scale,
                    size: size,
                    networkPreference: networkPreference,
                    grid: grid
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
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}
