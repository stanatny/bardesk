import SwiftUI
import UniformTypeIdentifiers

/// 背景层：素色或主题图（按 cover 铺满）+ 动效层 + 暗色遮罩（保留色相）。
/// 主题切换用两个常驻槽位交叉淡化：先给不可见的槽位换内容，再翻转活动槽位，
/// 两张图的透明度由 Core Animation 插值；离屏截图没有动画，直接呈现新图。
/// 同步读取位图缓存，避免每秒重复解码，也保证 ImageRenderer 截图模式即时出图。
struct BackdropView: View, Equatable {
    let theme: String
    var regular: Bool = false
    /// 暗化遮罩强度：1 = 默认，越小越亮，越大越暗
    var dimming: Double = 1
    /// 用户选定的动效档位
    var motion: BackgroundMotion = .still
    var motionSpeed: Double = 1
    var videoSource: VideoBackdropSource?
    var customImage: CustomImageSource?

    /// 主题切换的交叉淡化时长
    static let crossfade: TimeInterval = 1.2

    @ObservedObject private var environment = MotionEnvironment.shared
    @Environment(\.bardeskStaticRender) private var staticRender
    /// 着色器可用性与视频播放状态（决定实际生效的档位）
    @ObservedObject private var engineStatus = BackgroundEngineStatus.shared
    /// 交叉淡化的双缓冲状态（CLT SDK 没有 @State 宏插件，界面状态统一由 ObservableObject 持有）
    @StateObject private var crossfade = CrossfadeState()

    static func == (lhs: BackdropView, rhs: BackdropView) -> Bool {
        lhs.theme == rhs.theme && lhs.regular == rhs.regular && lhs.dimming == rhs.dimming
            && lhs.motion == rhs.motion && lhs.motionSpeed == rhs.motionSpeed && lhs.videoSource == rhs.videoSource
            && lhs.customImage == rhs.customImage
    }

    /// 着色器档要不要同时保留轻量光带；只有对比测量时用 BARDESK_SHADER_BANDS=0 关掉
    private static let shaderBandsEnabled = ProcessInfo.processInfo.environment["BARDESK_SHADER_BANDS"] != "0"
    /// 实际生效的动效档位（环境降级 + 着色器可用性）
    private var effectiveMotion: BackgroundMotion {
        var requested = motion
        if requested == .shader && engineStatus.shaderUnavailable { requested = .subtle }
        return BackgroundPolicy.effectiveMotion(
            requested: requested, lowPower: environment.lowPower, reduceMotion: environment.reduceMotion
        )
    }

    /// 视频档是否真的有可播放的源：没有选文件或上次播放失败时，画面回到主题图 + 轻量动效
    private var videoPlayable: Bool {
        videoSource != nil && engineStatus.videoFailure == nil
    }

    var body: some View {
        let pair = crossfade.slots.count == 2 ? crossfade.slots : [theme, theme]
        let palette = (BackgroundTheme(rawValue: theme) ?? .nebula).motionPalette
        ZStack {
            Self.solidBackground
            BackdropImage(theme: pair[0], regular: regular, customImage: customImage)
                .opacity(crossfade.active == 0 ? 1 : 0)
            BackdropImage(theme: pair[1], regular: regular, customImage: customImage)
                .opacity(crossfade.active == 1 ? 1 : 0)
            if !staticRender {
                motionLayers(palette)
            }
            Self.dimOverlay(regular: regular, dimming: dimming)
        }
        .animation(.easeInOut(duration: Self.crossfade), value: crossfade.active)
        .onAppear {
            if crossfade.slots.isEmpty {
                crossfade.slots = [theme, theme]
                crossfade.active = 0
            }
        }
        .onChange(of: theme) { _, new in
            var pair = crossfade.slots.count == 2 ? crossfade.slots : [new, new]
            guard pair[crossfade.active] != new else { return }
            pair[1 - crossfade.active] = new
            crossfade.slots = pair
            crossfade.active = 1 - crossfade.active
        }
        .ignoresSafeArea()
    }

    // MARK: 动效层

    @ViewBuilder
    private func motionLayers(_ palette: MotionPalette) -> some View {
        let paused = !environment.renderingAllowed
        switch effectiveMotion {
        case .still:
            EmptyView()
        case .subtle:
            MotionLayerView(palette: palette, speed: motionSpeed, paused: paused)
        case .shader:
            // 对比用：BARDESK_SHADER_BANDS=0 时着色器档不叠轻量光带（看画面差多少、省多少 CPU）；正常运行都叠
            if Self.shaderBandsEnabled {
                MotionLayerView(palette: palette, speed: motionSpeed, paused: paused)
            }
            ShaderBackdropView(
                palette: palette,
                speed: motionSpeed,
                seed: (BackgroundTheme(rawValue: theme) ?? .nebula).shaderSeed,
                paused: paused,
                onUnavailable: { reason in
                    guard !engineStatus.shaderUnavailable else { return }
                    Log.warn("shader backdrop unavailable, falling back to subtle motion: \(reason)")
                    engineStatus.markShaderUnavailable(reason)
                }
            )
        case .video where videoPlayable:
            if let videoSource {
                VideoBackdropView(source: videoSource, paused: paused)
            }
        default:
            // 视频档没有可播放的源：保持轻量动态，画面不至于完全静止
            MotionLayerView(palette: palette, speed: motionSpeed, paused: paused)
        }
    }

    // MARK: 素色与遮罩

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

    /// 暗色遮罩的基准透明度（自左上到右下）；宽屏整体略深一点
    private static let compactDim: [Double] = [0.40, 0.30, 0.42]
    private static let regularDim: [Double] = [0.44, 0.34, 0.46]

    /// 遮罩强度系数（0.5–1.6；非法值回到 1）
    private static func dimFactor(_ dimming: Double) -> Double {
        min(1.6, max(0.5, dimming.isFinite ? dimming : 1))
    }

    /// 遮罩在画面中心的透明度：偏好页「背景暗化遮罩」的百分比就是它，
    /// 所以默认强度下长条屏是 30%、宽屏是 34%，拉到最大也不超过 85%
    static func dimCenterOpacity(regular: Bool, dimming: Double) -> Double {
        min(0.85, (regular ? regularDim : compactDim)[1] * dimFactor(dimming))
    }

    static func dimOverlay(regular: Bool, dimming: Double) -> some View {
        let base = regular ? regularDim : compactDim
        let factor = dimFactor(dimming)
        // 遮罩盖在动效层之上：光带再亮也不改变前景文字的对比度下限
        return LinearGradient(
            colors: base.map { Color.black.opacity(min(0.85, $0 * factor)) },
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// 单张主题图：按视口尺寸取位图，cover 铺满并居中裁切
struct BackdropImage: View {
    let theme: String
    let regular: Bool
    /// 主题为「自定义图片」时解码这张图；其它主题忽略
    var customImage: CustomImageSource? = nil

    @Environment(\.displayScale) private var displayScale

    /// 自定义图片的文件地址；没有选过图片或书签损坏时为 nil（画面落到素色）
    static func customImageURL(theme: String, source: CustomImageSource?) -> URL? {
        guard theme == BackgroundTheme.customImage.rawValue, let source else { return nil }
        let url = source.resolveURL()
        // 书签损坏时可能解析出空路径，甚至根目录；只接受可读的、类型是图片的常规文件
        guard !url.path.isEmpty, !url.hasDirectoryPath,
              UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
              FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        return url
    }

    var body: some View {
        GeometryReader { geo in
            if let image = BackdropImageStore.image(
                theme: theme, viewport: geo.size, scale: displayScale, regular: regular,
                fileURL: Self.customImageURL(theme: theme, source: customImage)
            ) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
        }
    }
}

/// 背景交叉淡化的双缓冲状态：两个常驻槽位各自显示的主题，以及当前完全显示的槽位
@MainActor
final class CrossfadeState: ObservableObject {
    @Published var slots: [String] = []
    @Published var active = 0
}
