import AVFoundation
import AppKit
import SwiftUI

/// 本地视频背景：静音无缝循环播放用户导入的视频，覆盖在主题图之上；窗口隐藏、睡眠或低电量时暂停。
/// 视频不可用时保持图层透明，画面回到主题图，不打断仪表盘。
struct VideoBackdropView: NSViewRepresentable {
    let source: VideoBackdropSource?
    let paused: Bool

    func makeNSView(context: Context) -> VideoHostView {
        let view = VideoHostView()
        view.update(source: source)
        view.setPaused(paused)
        return view
    }

    func updateNSView(_ view: VideoHostView, context: Context) {
        view.update(source: source)
        view.setPaused(paused)
    }
}

final class VideoHostView: NSView {
    private let hostLayer = CALayer()
    private let playerLayer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var statusObservation: NSKeyValueObservation?
    /// 最近一次请求的源（适配档里的值）；`currentSource` 是实际加载中的
    private var requestedSource: VideoBackdropSource?
    private var currentSource: VideoBackdropSource?
    private var scopedURL: URL?
    private var scopedAccess = false
    private var paused = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = hostLayer
        hostLayer.isOpaque = false
        playerLayer.videoGravity = .resizeAspectFill
        hostLayer.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 背景层不参与鼠标命中，点击照常落到下方内容
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
    }

    func update(source: VideoBackdropSource?) {
        requestedSource = source
        sync()
    }

    func setPaused(_ value: Bool) {
        guard value != paused else { return }
        paused = value
        applyPausedState()
    }

    /// 被移出视图树（切换档位或换屏）后不会再收到 update：这里停掉播放并释放文件访问；
    /// 视图重新挂回时按最近一次请求的源恢复
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil, currentSource != nil {
            teardown()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        sync()
    }

    /// 让播放状态跟上最近一次请求的源；尚未挂到窗口时先不加载
    private func sync() {
        guard window != nil, requestedSource != currentSource else { return }
        teardown()
        currentSource = requestedSource
        guard let source = currentSource else { return }
        let url = source.resolveURL()
        guard !url.path.isEmpty, FileManager.default.isReadableFile(atPath: url.path) else {
            // 等当前视图更新结束后再发布错误，避免在 SwiftUI 布局过程中切换背景。
            DispatchQueue.main.async { [weak self] in
                guard let self, self.player == nil, self.currentSource == source else { return }
                self.report("file is not readable", for: source)
            }
            return
        }
        scopedURL = url
        if url.startAccessingSecurityScopedResource() {
            scopedAccess = true
        }
        let item = AVPlayerItem(url: url)
        let queue = AVQueuePlayer()
        // 无论视频带不带音轨一律静音
        queue.isMuted = true
        looper = AVPlayerLooper(player: queue, templateItem: item)
        player = queue
        playerLayer.player = queue
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self, weak queue] item, _ in
            guard item.status == .failed else { return }
            let detail = item.error?.localizedDescription ?? "no error detail"
            DispatchQueue.main.async { [weak self, weak queue] in
                // 切屏或重新加载后，旧播放器延迟送达的失败不能停掉新播放器。
                guard let self, let queue, self.player === queue, self.currentSource == source else { return }
                self.report("playback failed: \(detail)", for: source)
            }
        }
        applyPausedState()
    }

    private func applyPausedState() {
        guard let player else { return }
        if paused {
            player.pause()
        } else {
            player.play()
        }
        Log.info("video backdrop \(paused ? "paused" : "playing") muted=\(player.isMuted) file=\(currentSource?.fileName ?? "-")")
    }

    private func report(_ reason: String, for source: VideoBackdropSource) {
        Log.warn("video backdrop unavailable file=\(source.fileName): \(reason)")
        BackgroundEngineStatus.shared.reportVideoFailure(for: source, reason: reason)
        stopPlayback()
    }

    /// 停止播放并释放对文件的访问，图层保持透明
    private func teardown() {
        stopPlayback()
        if scopedAccess, let scopedURL {
            scopedURL.stopAccessingSecurityScopedResource()
        }
        scopedAccess = false
        scopedURL = nil
        currentSource = nil
    }

    private func stopPlayback() {
        statusObservation?.invalidate()
        statusObservation = nil
        player?.pause()
        playerLayer.player = nil
        looper = nil
        player = nil
    }
}
