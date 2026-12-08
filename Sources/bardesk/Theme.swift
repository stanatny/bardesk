import SwiftUI

/// 设计 tokens，对应 docs/视觉设计方案-v1.md §2
enum Theme {
    // 颜色
    static let text = Color(red: 0.92, green: 0.96, blue: 1.00)
    static let textMuted = Color(red: 0.78, green: 0.88, blue: 1.00).opacity(0.60)
    static let cpu = Color(red: 0.176, green: 0.831, blue: 0.749)      // #2dd4bf teal
    static let memory = Color(red: 0.655, green: 0.545, blue: 0.980)   // #a78bfa violet
    static let netDown = Color(red: 0.133, green: 0.827, blue: 0.933)  // #22d3ee cyan
    static let netUp = Color(red: 0.957, green: 0.447, blue: 0.714)    // #f472b6 magenta
    static let disk = Color(red: 0.984, green: 0.749, blue: 0.141)     // #fbbf24 amber

    // 字体：数字用 DIN Alternate（macOS 自带），标签用系统等宽，中文用系统字体
    static func number(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .custom("DINAlternate-Bold", size: size)
    }
    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func caption(_ size: CGFloat) -> Font {
        .custom("Menlo-Regular", size: size)
    }
}

/// 文字光晕修饰符：与指标同色，模拟设计稿中的发光数字
struct Glow: ViewModifier {
    /// 启动时一次性读取环境变量，避免每次刷新都拷贝整个进程环境字典
    private static let hideGlow: Bool = ProcessInfo.processInfo.environment["BARDESK_HIDE"]?.contains("glow") == true

    let color: Color
    let radius: CGFloat
    func body(content: Content) -> some View {
        if Self.hideGlow {
            content.foregroundStyle(color)
        } else {
            content.foregroundStyle(color).shadow(color: color.opacity(0.6), radius: radius)
        }
    }
}

extension View {
    func glow(_ color: Color, radius: CGFloat = 10) -> some View {
        modifier(Glow(color: color, radius: radius))
    }
}

/// 负载语义色：进度 / 液面 / 格子按负载变色，外框与数字仍用指标色
enum LoadColor {
    static let green = Color(red: 0.204, green: 0.827, blue: 0.600)   // #34d399
    static let yellow = Color(red: 0.984, green: 0.749, blue: 0.141)  // #fbbf24
    static let red = Color(red: 0.973, green: 0.443, blue: 0.443)     // #f87171

    static func color(for ratio: Double) -> Color {
        let r = max(0, min(ratio, 1))
        if r < 0.60 { return green }
        if r < 0.85 { return yellow }
        return red
    }
}
