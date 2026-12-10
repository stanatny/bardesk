import Foundation
import IOKit

/// GPU 采集器：遍历 IOAccelerator 服务读取 PerformanceStatistics（免 root）。
/// 每次采样后立即释放 io_object_t 与 CF 对象，不泄漏内核端口。
final class GPUProvider: MetricProvider {
    let kind: MetricKind = .gpu
    let interval: TimeInterval

    private(set) var metrics = GPUMetrics()

    init(interval: TimeInterval) {
        self.interval = interval
    }

    func sample() {
        // macOS 27 SDK 已移除 IOServiceGetMatchingIterator；Apple Silicon 只有一个 IOAccelerator，
        // 这里取匹配到的第一个服务（多 GPU 机器只读取第一块）
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else {
            metrics = GPUMetrics()
            return
        }
        let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
        IOObjectRelease(service)

        guard let stats else {
            metrics = GPUMetrics()
            return
        }
        let device = Self.number(stats["Device Utilization %"]) ?? 0
        var next = metrics
        next.isAvailable = true
        next.devicePercent = device.rounded()
        next.rendererPercent = (Self.number(stats["Renderer Utilization %"]) ?? device).rounded()
        next.tilerPercent = (Self.number(stats["Tiler Utilization %"]) ?? 0).rounded()
        // 显存取整到 MiB，读数不变时 Equatable 判等成立，界面不重绘
        next.vramInUseBytes = ((Self.number(stats["In use system memory"]) ?? 0) / 1_048_576).rounded() * 1_048_576
        next.vramAllocatedBytes = ((Self.number(stats["Alloc system memory"]) ?? 0) / 1_048_576).rounded() * 1_048_576
        metrics = next
    }

    /// 兼容 CFNumber 与旧式 5 字节 fP1（首字节为长度 4，其后 float32 小端）
    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let data = value as? Data, data.count >= 5, data[data.startIndex] == 4 {
            let bits = data.subdata(in: (data.startIndex + 1)..<(data.startIndex + 5))
            let raw: UInt32 = bits.withUnsafeBytes { $0.load(as: UInt32.self) }
            return Double(Float(bitPattern: raw))
        }
        return nil
    }
}
