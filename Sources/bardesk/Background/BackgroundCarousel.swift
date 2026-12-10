import AppKit
import Combine

/// 定时轮播：按目标屏的轮播配置计时，到点或从睡眠唤醒时切到轮播序列的下一张。
/// 切换动作交由 AppDelegate 完成（写回适配档，设置页与菜单随之同步），这里只管调度。
@MainActor
final class BackgroundCarousel {
    static let shared = BackgroundCarousel()

    /// 到点（"timer"）或唤醒（"wake"）时调用
    var onAdvance: ((String) -> Void)?

    private var timer: DispatchSourceTimer?
    private var cancellables = Set<AnyCancellable>()
    private var started = false
    /// 当前生效的轮播间隔
    private var interval: SlideshowInterval = .off
    /// 本次运行里是否已经切换过主题：调试用的背景覆盖只决定起始主题，切换之后以写回适配档的值为准
    private(set) var hasAdvanced = false
    /// 上次排定时的键：目标屏、间隔与当前主题都没变就不重新计时
    private var scheduledKey = ""
    private var shuffleKey = ""
    private var shuffle = BackgroundShuffle()

    func start() {
        guard !started else { return }
        started = true
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.interval == .onWake else { return }
                self.onAdvance?("wake")
            }
            .store(in: &cancellables)
    }

    /// 目标屏消失后取消旧计时器，避免后台继续修改已经失去目标的适配档。
    func stopScheduling() {
        timer?.cancel()
        timer = nil
        interval = .off
        scheduledKey = ""
        shuffleKey = ""
        shuffle = BackgroundShuffle()
    }

    func markAdvanced() {
        hasAdvanced = true
    }

    /// 静态与动态各用自己的目录推进，抽签袋不接受另一类型的条目。
    func nextWallpaper(after current: String, kind: WallpaperKind, config: SlideshowConfig) -> String {
        let sequence = BackgroundPolicy.wallpaperIDs(kind: kind, selected: config.themes)
        switch config.order {
        case .sequential:
            return BackgroundPolicy.nextWallpaper(after: current, in: sequence)
        case .shuffle:
            return shuffle.next(after: current, in: sequence)
        }
    }

    func nextTheme(after current: BackgroundTheme, config: SlideshowConfig) -> BackgroundTheme {
        BackgroundTheme(rawValue: nextWallpaper(after: current.rawValue, kind: .still, config: config)) ?? current
    }

    func nextDynamicWallpaper(after current: DynamicWallpaper, config: SlideshowConfig) -> DynamicWallpaper {
        DynamicWallpaper(rawValue: nextWallpaper(after: current.rawValue, kind: .dynamic, config: config)) ?? current
    }

    /// 排定或重排计时器。间隔为关闭 / 每次唤醒时不计时；主题、间隔或目标屏变化后重新计时。
    func schedule(displayID: CGDirectDisplayID, config: SlideshowConfig, current: String, kind: WallpaperKind = .still) {
        let selectionKey = "\(displayID)|\(kind.rawValue)|\(config.order.rawValue)|\(config.themes.joined(separator: ","))"
        if selectionKey != shuffleKey {
            shuffleKey = selectionKey
            shuffle = BackgroundShuffle()
        }
        let key = "\(selectionKey)|\(config.interval.rawValue)|\(config.seconds ?? 0)|\(current)"
        guard key != scheduledKey else { return }
        scheduledKey = key
        interval = config.interval
        timer?.cancel()
        timer = nil
        guard let seconds = config.seconds else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + seconds, repeating: seconds, leeway: .milliseconds(Int(min(5, seconds * 0.05) * 1000)))
        timer.setEventHandler { [weak self] in self?.onAdvance?("timer") }
        timer.resume()
        self.timer = timer
        Log.info("background carousel scheduled every \(Int(seconds))s")
    }
}
