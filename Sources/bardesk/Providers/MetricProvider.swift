import Foundation
import IOKit
import IOKit.ps

// MARK: - 数据模型

/// 数据源种类：每个组件声明自己需要的种类，MetricsService 只启用当前屏幕用得到的数据源
enum MetricKind: String, CaseIterable, Codable, Hashable {
    case cpu
    case memory
    case network
    case disk
    case gpu
    case battery
    case thermal
    case power
    case fan
}

/// GPU 状态（IOAccelerator PerformanceStatistics）
struct GPUMetrics: Equatable {
    var isAvailable = false               // 是否成功读到过 PerformanceStatistics
    var devicePercent: Double = 0         // 设备总利用率 0...100
    var rendererPercent: Double = 0       // 渲染管线 0...100
    var tilerPercent: Double = 0          // 瓦片管线 0...100
    var vramInUseBytes: Double = 0        // 在用显存（取整到 MiB，避免每秒无意义刷新）
    var vramAllocatedBytes: Double = 0    // 已分配显存
}

/// 电池状态（IOKit.ps + AppleSmartBattery）
struct BatteryMetrics: Equatable {
    var isAvailable = false        // 已完成探测（知道有没有内置电池）
    var hasBattery = false
    var percent = 0                // 0...100
    var isCharging = false
    var isOnAC = false
    var isFull = false
    var minutesRemaining: Int?     // 充电：距充满；放电：可用时间
    var watts: Double?             // 充放电功率（W），方向由 isCharging 决定
    var healthPercent: Int?
    var cycleCount: Int?
}

enum ThermalSource: Equatable {
    case none          // 尚无数据
    case hid           // IOHIDEventSystem PMU 传感器
    case smc           // AppleSMC 温度键
    case thermalState  // ProcessInfo.thermalState 兜底
}

enum ThermalPressure: Int, Equatable {
    case unknown = -1
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3

    static func from(_ state: ProcessInfo.ThermalState) -> ThermalPressure {
        switch state {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .unknown
        }
    }
}

/// 温度分区（同一传感器家族的均温），供皮肤 B 的分区温控矩阵使用
struct ThermalChannel: Equatable, Identifiable {
    let id: String      // 短标签，如 "PMU-D"
    let celsius: Double
}

struct ThermalMetrics: Equatable {
    var socCelsius: Double?          // SoC 均温
    var socPeakCelsius: Double?      // SoC 峰值
    var sensorCount = 0
    var source: ThermalSource = .none
    var pressure: ThermalPressure = .unknown
    var channels: [ThermalChannel] = []   // 按温度降序，最多 5 路

    /// 温控组件底部的紧凑分区读数；完整列表仍可在组件提示中查看。
    static func zoneSummary(_ channels: [ThermalChannel], limit: Int = 5) -> String {
        channels.prefix(max(0, limit)).map { "\($0.id) \(Int($0.celsius.rounded()))°" }.joined(separator: " · ")
    }
}

/// 功耗历史：按时间戳保存最近采样，对外给出「最近 30 秒、每格 1 秒」的等宽序列
struct PowerHistory: Equatable {
    struct Sample: Equatable {
        let time: TimeInterval
        let watts: Double
    }

    private(set) var samples: [Sample] = []

    mutating func push(time: TimeInterval, watts: Double) {
        samples.append(Sample(time: time, watts: watts))
        if samples.count > 40 {
            samples.removeFirst(samples.count - 40)
        }
    }

    /// 最近 count 秒、每格 1 秒的序列（旧 → 新）；首个采样之前的格子为 0
    func bins(now: TimeInterval, count: Int = 30) -> [Double] {
        var result = [Double](repeating: 0, count: count)
        guard let first = samples.first else { return result }
        let start = now - Double(count)
        var index = 0
        var last: Double?
        for i in 0..<count {
            let binEnd = start + Double(i + 1)
            while index < samples.count, samples[index].time <= binEnd {
                last = samples[index].watts
                index += 1
            }
            if let last, first.time <= binEnd {
                result[i] = last
            }
        }
        return result
    }
}

struct PowerMetrics: Equatable {
    var watts: Double?                     // 整机功耗（取整到 0.1 W）
    var usesFallback = false               // PSTR 不可用时回退 PDTR
    var history: [Double] = []             // 最近 30 秒，每格 1 秒
    var peak30s: Double?                   // 30 秒峰值
}

struct FanMetrics: Equatable {
    var isAvailable = false
    var hasFan = false
    var rpm: [Int] = []                    // 各风扇当前转速
    var minRpm: [Int] = []
    var maxRpm: [Int] = []
}

/// 启动时一次性探测的硬件能力（影响布局：无电池的台式机自动隐藏电池组件）
struct HardwareCapabilities: Equatable {
    var hasBattery: Bool? = nil       // nil = 尚未探测
}

// MARK: - 提供者协议与调度

/// 指标提供者：只在当前屏幕启用了依赖它的组件时才被采样。
/// begin / end / sample 全部在 MetricsService 的后台串行队列上调用。
protocol MetricProvider: AnyObject {
    var kind: MetricKind { get }
    /// 采样间隔（秒）
    var interval: TimeInterval { get }
    /// 进入活跃集合：启动常驻资源（SMC 连接、IOHID 线程等）
    func begin()
    /// 一次采样
    func sample()
    /// 离开活跃集合：停止常驻资源
    func end()
}

extension MetricProvider {
    func begin() {}
    func end() {}
}

/// 各数据源的分级采样节奏：CPU / GPU / 网络跟随刷新间隔，温度 / 功耗 / 风扇 2 秒，电池 10 秒，磁盘 15 秒
enum MetricSchedule {
    static func interval(for kind: MetricKind, refreshInterval: TimeInterval) -> TimeInterval {
        switch kind {
        case .cpu, .memory, .network, .gpu:
            return max(1.0, refreshInterval)
        case .thermal, .power, .fan:
            return max(2.0, refreshInterval)
        case .battery:
            return max(10.0, refreshInterval)
        case .disk:
            return max(15.0, refreshInterval)
        }
    }
}
