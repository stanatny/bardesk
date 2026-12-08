import SwiftUI

/// 背景层：素色或主题图（按 cover 铺满 + 暗色遮罩，保留色相）。当前底图缓存，避免每秒解码。
struct BackdropView: View {
    let theme: String
    var regular: Bool = false
    @StateObject private var holder = BackdropHolder()

    var body: some View {
        ZStack {
            BackdropView.solidBackground
            if let image = holder.image {
                GeometryReader { geo in
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .overlay(Color.black.opacity(regular ? 0.42 : 0.38))   // 暗色遮罩，保留背景色相
                }
            }
        }
        .ignoresSafeArea()
        .onAppear { holder.show(theme, regular: regular) }
        .onChange(of: theme) { _, t in holder.show(t, regular: regular) }
        .onChange(of: regular) { _, r in holder.show(theme, regular: r) }
    }

    static var solidBackground: some View {
        LinearGradient(colors: [Color(red: 0.07, green: 0.08, blue: 0.11), Color(red: 0.03, green: 0.035, blue: 0.05)], startPoint: .top, endPoint: .bottom)
    }

    private static var cache: [String: NSImage] = [:]

    /// 资源查找：常规尺寸缺失时优先裁切同主题长条图，再回退 Nebula / 任一主题
    static func load(_ theme: String, regular: Bool) -> NSImage? {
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

/// 背景图持有者（CLT 的 SDK 没有 @State 宏，改用 ObservableObject）
@MainActor
final class BackdropHolder: ObservableObject {
    @Published var image: NSImage?
    func show(_ theme: String, regular: Bool) { image = BackdropView.load(theme, regular: regular) }
}

/// 指标桌面：共用背景层 + 按皮肤分发前景
struct MetricsPage: View {
    @ObservedObject var metrics: MetricsService
    let layout: LayoutMode
    let unit: CGFloat
    let size: CGSize
    var background: String = "nebula"
    var skin: Skin = .dial

    var body: some View {
        ZStack {
            BackdropView(theme: background, regular: layout == .regular)
            switch skin {
            case .dial: DialSkinPage(metrics: metrics, layout: layout, unit: unit, size: size)
            case .matrix: MatrixSkinPage(metrics: metrics, layout: layout, unit: unit, size: size)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}
