import Foundation
import CBridge

/// IOHID 温度传感器读数
struct ThermalSensorReading: Equatable {
    let name: String
    let celsius: Double
}

/// 跨线程原子标志（避免依赖三方并发库）
final class AtomicFlag {
    private let lock = NSLock()
    private var value: Bool

    init(_ value: Bool = false) {
        self.value = value
    }

    var isSet: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }
}

/// Apple Silicon PMU 温度传感器客户端（IOHIDEventSystem 私有接口，免 root）。
///
/// 约束（2026-12-09 实测）：IOHIDEventSystemClient 必须先调度到 runloop 并留出匹配投递时间，
/// 之后在同一一线程读取事件；未调度就读事件会让进程在 IOKit 内部崩溃。
/// 因此这里用一个独立线程 + 专属 runloop 承载全部 IOHID 调用，其它线程只读加锁缓存的快照。
final class IOHIDThermalClient {
    static let shared = IOHIDThermalClient()

    private let stopRequested = AtomicFlag()
    private let lock = NSLock()
    private var readings: [ThermalSensorReading] = []
    private var didLogFirstResult = false
    private var runLoopRef: CFRunLoop?          // 仅在启动握手期间读写
    private var thread: Thread?                 // 仅主线程读写
    private(set) var isRunning = false          // 仅主线程读写

    private init() {}

    /// 启动采样线程；重复调用无副作用
    func start(interval: TimeInterval) {
        guard thread == nil, !isRunning else { return }
        isRunning = true
        stopRequested.isSet = false
        let t = Thread { [weak self] in
            guard let self else { return }
            self.hidThreadMain(interval: interval)
        }
        t.name = "bardesk.hid-thermal"
        t.qualityOfService = .utility
        thread = t
        t.start()
    }

    /// 停止采样线程并释放客户端
    func stop() {
        guard thread != nil, !stopRequested.isSet else { return }
        stopRequested.isSet = true
        if let runLoopRef {
            CFRunLoopStop(runLoopRef)
        }
        thread = nil
        isRunning = false
    }

    /// 最近一次采样结果（线程安全）
    var latest: [ThermalSensorReading] {
        lock.lock()
        defer { lock.unlock() }
        return readings
    }

    // MARK: - IOHID 线程

    private func hidThreadMain(interval: TimeInterval) {
        let runLoop = RunLoop.current
        runLoopRef = runLoop.getCFRunLoop()

        guard let client = bd_hid_client_create() else {
            Log.error("hid thermal client create failed")
            finishOnMain()
            return
        }
        bd_hid_schedule(client, runLoopRef, CFRunLoopMode.defaultMode.rawValue)
        if bd_hid_set_temperature_matching(client) != 0 {
            Log.warn("hid thermal matching rejected")
        }

        // 首次采样推迟一个间隔，给系统留出传感器匹配与事件投递时间
        let timer = Timer(timeInterval: max(1.0, interval), repeats: true) { [weak self] _ in
            self?.poll(client: client)
        }
        runLoop.add(timer, forMode: .default)

        // 常驻 runloop：只在定时器到期时醒来处理采样，不做周期性空转；
        // stop() 通过 CFRunLoopStop 唤醒，即使唤醒信号早于进入 runloop，下一次定时器触发后也会退出
        while !stopRequested.isSet {
            _ = runLoop.run(mode: .default, before: .distantFuture)
        }

        timer.invalidate()
        bd_hid_client_release(client)
        runLoopRef = nil
        finishOnMain()
    }

    private func finishOnMain() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.thread = nil
            self.isRunning = false
        }
    }

    /// 在 IOHID 线程上执行：事件接口只在该线程调用
    private func poll(client: UnsafeMutableRawPointer) {
        var sensors = [bd_hid_sensor_t](repeating: bd_hid_sensor_t(), count: Int(BD_HID_MAX_SENSORS))
        let count = Int(bd_hid_read_temperatures(client, &sensors, Int32(sensors.count)))
        guard count > 0 else { return }
        var result: [ThermalSensorReading] = []
        result.reserveCapacity(count)
        for item in sensors.prefix(count) {
            guard item.has_value == 1, item.celsius.isFinite else { continue }
            let name = withUnsafePointer(to: item.name) { raw in
                raw.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: item.name) / MemoryLayout<CChar>.stride) {
                    String(cString: $0)
                }
            }
            result.append(ThermalSensorReading(name: name, celsius: item.celsius))
        }
        lock.lock()
        readings = result
        lock.unlock()
        if !didLogFirstResult, !result.isEmpty {
            didLogFirstResult = true
            Log.info("hid thermal sensors ready count=\(result.count)")
        }
    }
}
