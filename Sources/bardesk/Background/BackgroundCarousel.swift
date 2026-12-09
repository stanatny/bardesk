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

    func markAdvanced() {
        hasAdvanced = true
    }

    /// 排定或重排计时器。间隔为关闭 / 每次唤醒时不计时；主题、间隔或目标屏变化后重新计时。
    func schedule(displayID: CGDirectDisplayID, config: SlideshowConfig, current: String) {
        let key = "\(displayID)|\(config.interval.rawValue)|\(current)"
        guard key != scheduledKey else { return }
        scheduledKey = key
        interval = config.interval
        timer?.cancel()
        timer = nil
        guard let seconds = interval.seconds else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + seconds, repeating: seconds, leeway: .seconds(5))
        timer.setEventHandler { [weak self] in self?.onAdvance?("timer") }
        timer.resume()
        self.timer = timer
        Log.info("background carousel scheduled every \(Int(seconds))s")
    }
}
