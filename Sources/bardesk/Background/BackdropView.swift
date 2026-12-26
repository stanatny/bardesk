import SwiftUI
import UniformTypeIdentifiers

/// 背景层按类型独立渲染：静态图库，或程序化动态场景 / 用户视频。
/// 静态主题切换保留不透明底图，新图在上层淡入；连续点击时只保留最后一个待切换目标。
/// 两个图层常驻，透明度由 Core Animation 插值；离屏截图直接呈现所选图片。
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
    var wallpaperKind: WallpaperKind = .still
    var dynamicWallpaper: DynamicWallpaper = .aurora
    var transitionSeconds: TimeInterval = SlideshowConfig.defaultTransitionSeconds

    @ObservedObject private var environment = MotionEnvironment.shared
    @Environment(\.bardeskStaticRender) private var staticRender
    /// 着色器可用性与视频播放状态（决定实际生效的档位）
    @ObservedObject private var engineStatus = BackgroundEngineStatus.shared
    /// 交叉淡化的双缓冲状态（CLT SDK 没有 @State 宏插件，界面状态统一由 ObservableObject 持有）
    @StateObject private var crossfade = CrossfadeState()

    static func == (lhs: BackdropView, rhs: BackdropView) -> Bool {
        lhs.theme == rhs.theme && lhs.regular == rhs.regular && lhs.dimming == rhs.dimming
            && lhs.motion == rhs.motion && lhs.motionSpeed == rhs.motionSpeed && lhs.videoSource == rhs.videoSource
            && lhs.customImage == rhs.customImage && lhs.wallpaperKind == rhs.wallpaperKind
            && lhs.dynamicWallpaper == rhs.dynamicWallpaper
            && lhs.transitionSeconds == rhs.transitionSeconds
    }

    /// 动态节能时保留所选场景的当前帧，绝不切换到静态图库里的另一张图片。
    private var dynamicPaused: Bool {
        !environment.renderingAllowed || environment.lowPower || environment.reduceMotion
    }

    var body: some View {
        ZStack {
            Self.solidBackground
            if wallpaperKind == .dynamic {
                dynamicContent
            } else {
                stillContent
            }
            Self.dimOverlay(regular: regular, dimming: dimming)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var dynamicContent: some View {
        DynamicWallpaperPoster(scene: dynamicWallpaper)
        if !staticRender {
            if motion == .video, let videoSource, engineStatus.videoFailure(for: videoSource) == nil {
                VideoBackdropView(source: videoSource, paused: dynamicPaused)
            } else if !engineStatus.shaderUnavailable {
                ProceduralWallpaperView(
                    scene: dynamicWallpaper,
                    speed: motionSpeed,
                    paused: dynamicPaused,
                    renderingAllowed: environment.renderingAllowed,
                    onUnavailable: { reason in
                        DispatchQueue.main.async {
                            guard !engineStatus.shaderUnavailable else { return }
                            Log.warn("dynamic wallpaper unavailable, keeping scene poster: \(reason)")
                            engineStatus.markShaderUnavailable(reason)
                        }
                    }
                )
            }
        }
    }

    private var stillSource: StillBackdropSource {
        StillBackdropSource(theme: theme,
                            customImage: theme == BackgroundTheme.customImage.rawValue ? customImage : nil)
    }

    /// 底层始终不透明，上层从 0 淡入到 1，避免两层同时半透明时露出暗底。
    private var stillContent: some View {
        let source = stillSource
        let base = crossfade.base ?? source
        let incoming = crossfade.incoming ?? base
        return ZStack {
            stillLayer(base)
            stillLayer(incoming)
                .compositingGroup()
                .opacity(crossfade.incomingOpacity)
        }
        .onAppear { crossfade.reset(to: source) }
        .onChange(of: source) { _, new in
            crossfade.request(new, duration: transitionSeconds, immediate: staticRender)
        }
        .onChange(of: transitionSeconds) { _, new in
            if SlideshowConfig.clampedTransitionSeconds(new) == 0 { crossfade.reset(to: source) }
        }
        .onDisappear { crossfade.reset(to: source) }
    }

    private func stillLayer(_ source: StillBackdropSource) -> some View {
        ZStack {
            Self.solidBackground
            GeometryReader { geometry in
                BackdropImage(theme: source.theme, regular: WallpaperFraming.useTallSource(geometry.size),
                              customImage: source.customImage)
            }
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

/// 单张主题图：按视口尺寸取位图，cover 铺满并按场景裁切
struct BackdropImage: View {
    let theme: String
    let regular: Bool
    /// 主题为「自定义图片」时解码这张图；其它主题忽略
    var customImage: CustomImageSource? = nil

    @Environment(\.displayScale) private var displayScale

    /// 自定义图片的文件地址；没有选过图片或书签损坏时为 nil（画面落到素色）
    static func customImageURL(theme: String, source: CustomImageSource?) -> URL? {
        guard theme == BackgroundTheme.customImage.rawValue, let source else { return nil }
        return validatedURL(source.resolveURL())
    }

    nonisolated static func validatedURL(_ url: URL) -> URL? {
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

/// 源文件随图层保存，切换两张自定义图片时不会把旧图层提前替换成新文件。
struct StillBackdropSource: Equatable {
    let theme: String
    var customImage: CustomImageSource?
}

/// 静态背景的两层淡化状态：先完成当前过渡，再处理最近一次请求。
/// 完成回调带代次校验，切换分类、离开视图或设置为立即切换后不会再触发旧请求。
@MainActor
final class CrossfadeState: ObservableObject {
    @Published private(set) var base: StillBackdropSource?
    @Published private(set) var incoming: StillBackdropSource?
    @Published private(set) var incomingOpacity: Double = 0
    private var pending: (source: StillBackdropSource, duration: TimeInterval)?
    private var generation = UUID()
    private var transitioning = false

    func reset(to source: StillBackdropSource) {
        generation = UUID()
        pending = nil
        transitioning = false
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            base = source
            incoming = source
            incomingOpacity = 0
        }
    }

    func request(_ source: StillBackdropSource, duration: TimeInterval, immediate: Bool) {
        let seconds = SlideshowConfig.clampedTransitionSeconds(duration)
        guard base != nil, !immediate, seconds > 0 else {
            reset(to: source)
            return
        }
        if transitioning {
            pending = source == incoming ? nil : (source, seconds)
            return
        }
        guard base != source else { return }
        let token = UUID()
        generation = token
        transitioning = true
        incoming = source
        withAnimation(.easeInOut(duration: seconds), completionCriteria: .logicallyComplete) {
            incomingOpacity = 1
        } completion: { [weak self] in
            guard let self, self.generation == token else { return }
            let next = self.pending
            self.reset(to: source)
            if let next {
                let ready = self.generation
                // 先提交不透明的新底图，再复用隐藏的上层；保留一帧避免两次状态写入被合并成硬切。
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                    guard let self, self.generation == ready else { return }
                    self.request(next.source, duration: next.duration, immediate: false)
                }
            }
        }
    }
}
