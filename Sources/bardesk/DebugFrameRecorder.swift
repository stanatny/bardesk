import CBridge
import CoreGraphics
import Foundation
import ImageIO

/// 调试用实窗帧录制器；生产渲染、窗口生命周期和动效时钟均不依赖它。
/// 可变状态只在 queue 上访问，定时器每次实际投递只取一帧，不补抓积压的 tick。
final class DebugFrameRecorder: @unchecked Sendable {
  private let queue = DispatchQueue(label: "bardesk.preview.capture", qos: .userInitiated)
  private let queueKey = DispatchSpecificKey<Bool>()
  private let windowNumber: UInt32
  private let directory: URL
  private let frameCount: Int
  private let framesPerSecond: Double

  private var timer: DispatchSourceTimer?
  private var activity: NSObjectProtocol?
  private var startedAt: UInt64 = 0
  private var nextFrame = 0
  private var writtenFrames = 0
  private var started = false
  private var finished = false

  init(windowNumber: UInt32, directory: String, frameCount: Int, framesPerSecond: Double) {
    self.windowNumber = windowNumber
    self.directory = URL(fileURLWithPath: directory, isDirectory: true)
    self.frameCount = max(1, frameCount)
    self.framesPerSecond = framesPerSecond.isFinite ? min(24, max(1, framesPerSecond)) : 4
    queue.setSpecific(key: queueKey, value: true)
  }

  deinit {
    // 析构时已无其它强引用，队列回调仅弱持有 self，因此此处拥有状态的独占访问。
    timer?.setEventHandler {}
    timer?.cancel()
    if let activity { ProcessInfo.processInfo.endActivity(activity) }
  }

  func start() {
    queue.async { [weak self] in self?.startOnQueue() }
  }

  /// 同步结束调试活动，保证应用退出或替换录制器时不遗留 latencyCritical 声明。
  func cancel() {
    if DispatchQueue.getSpecific(key: queueKey) == true {
      finishOnQueue(reason: "cancelled")
    } else {
      queue.sync { finishOnQueue(reason: "cancelled") }
    }
  }

  private func startOnQueue() {
    guard !started, !finished else { return }
    started = true
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      Log.warn("debug frame recording directory failed: \(error.localizedDescription)")
      finishOnQueue(reason: "directory-failed")
      return
    }

    activity = ProcessInfo.processInfo.beginActivity(
      options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
      reason: "Recording debug wallpaper preview"
    )
    startedAt = DispatchTime.now().uptimeNanoseconds
    let interval = max(1, Int((1_000_000_000 / framesPerSecond).rounded()))
    let source = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
    source.schedule(deadline: .now() + 1, repeating: .nanoseconds(interval), leeway: .nanoseconds(0))
    source.setEventHandler { [weak self] in self?.captureOnQueue() }
    timer = source
    source.resume()
    Log.info("debug frame recording started count=\(frameCount) fps=\(framesPerSecond) strict=true latencyCritical=true")
  }

  private func captureOnQueue() {
    guard !finished, nextFrame < frameCount else { return }
    let frame = nextFrame
    nextFrame += 1
    let started = DispatchTime.now().uptimeNanoseconds
    let elapsed = milliseconds(from: startedAt, to: started)
    let coalescedTicks = timer?.data ?? 1
    autoreleasepool {
      guard let image = bd_create_window_image(windowNumber)?.takeRetainedValue() else {
        Log.warn("window frame capture failed windowNumber=\(windowNumber) frame=\(frame)")
        return
      }
      let captured = DispatchTime.now().uptimeNanoseconds
      let path = directory.appendingPathComponent(String(format: "frame-%03d.png", frame))
      if writePNG(image, to: path) { writtenFrames += 1 }
      let encoded = DispatchTime.now().uptimeNanoseconds
      Log.info(
        "debug capture frame=\(frame) elapsedMs=\(String(format: "%.2f", elapsed)) captureMs=\(String(format: "%.2f", milliseconds(from: started, to: captured))) encodeMs=\(String(format: "%.2f", milliseconds(from: captured, to: encoded))) coalescedTicks=\(coalescedTicks)"
      )
    }
    if nextFrame == frameCount { finishOnQueue(reason: "completed") }
  }

  private func finishOnQueue(reason: String) {
    guard !finished else { return }
    finished = true
    timer?.setEventHandler {}
    timer?.cancel()
    timer = nil
    if let token = activity {
      ProcessInfo.processInfo.endActivity(token)
      activity = nil
    }
    Log.info("debug frame recording ended reason=\(reason) events=\(nextFrame) written=\(writtenFrames)")
  }

  private func writePNG(_ image: CGImage, to url: URL) -> Bool {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
      Log.warn("window capture destination failed path=\(url.path)")
      return false
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
      Log.warn("window capture encode failed path=\(url.path)")
      return false
    }
    Log.info("window captured to \(url.path)")
    return true
  }

  private func milliseconds(from start: UInt64, to end: UInt64) -> Double {
    Double(end - start) / 1_000_000
  }
}
