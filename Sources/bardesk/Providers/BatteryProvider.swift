import Foundation
import IOKit
import IOKit.ps

/// 电池采集器：公开 API IOPSCopyPowerSources* 读电量 / 充电状态 / 剩余时间，
/// 再从 IOKit 注册表 AppleSmartBattery 补充健康度与充放电瓦数。全部免 root。
///
/// 台式机没有内置电池：探测一次即标记 hasBattery = false，之后不再轮询；
/// 用户手动开启电池组件时界面显示「外接电源 · 无内置电池」稳态卡片。
/// 笔记本读数待 M4 Max 真机复测（OPEN_LOOPS T9）。
final class BatteryProvider: MetricProvider {
    let kind: MetricKind = .battery
    let interval: TimeInterval

    private(set) var metrics = BatteryMetrics()
    private let probedHasBattery: Bool

    init(interval: TimeInterval, probedHasBattery: Bool) {
        self.interval = interval
        self.probedHasBattery = probedHasBattery
        metrics.isAvailable = true
        metrics.hasBattery = probedHasBattery
        // 没有内置电池却在运行的机器必然由外接电源供电
        metrics.isOnAC = probedHasBattery ? Self.hasACSource() : true
    }

    /// 启动时一次性探测：电源列表里是否存在内置电池
    static func probeHasBattery() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return false
        }
        return sources.contains { source in
            Self.describe(snapshot, source)?["Type"] as? String == kIOPSInternalBatteryType
        }
    }

    private static func hasACSource() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return false
        }
        return sources.contains { source in
            guard let desc = describe(snapshot, source) else { return false }
            return (desc["Type"] as? String) == kIOPSInternalBatteryType
                || (desc["Power Source State"] as? String) == kIOPSACPowerValue
        }
    }

    private static func describe(_ snapshot: CFTypeRef, _ source: CFTypeRef) -> [String: Any]? {
        IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any]
    }

    func sample() {
        guard probedHasBattery else {
            return   // 台式机：不轮询
        }
        var next = metrics
        next.isAvailable = true
        next.hasBattery = true

        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let desc = Self.describe(snapshot, source), desc["Type"] as? String == kIOPSInternalBatteryType else { continue }
                let maxCapacity = (desc[kIOPSMaxCapacityKey] as? Int) ?? 100
                let current = (desc[kIOPSCurrentCapacityKey] as? Int) ?? 0
                next.percent = maxCapacity > 0 ? Int((Double(current) / Double(maxCapacity) * 100).rounded()) : current
                next.isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
                next.isOnAC = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
                let unknown = Int(kIOPSTimeRemainingUnknown)
                if next.isCharging {
                    let minutes = (desc[kIOPSTimeToFullChargeKey] as? Int) ?? unknown
                    next.minutesRemaining = minutes != unknown ? minutes : nil
                } else if !next.isOnAC {
                    let minutes = (desc[kIOPSTimeToEmptyKey] as? Int) ?? unknown
                    next.minutesRemaining = minutes != unknown ? minutes : nil
                } else {
                    next.minutesRemaining = nil
                }
                break
            }
        }

        // AppleSmartBattery：健康度、循环次数与充放电瓦数（InstantAmperage × Voltage）
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if battery != 0 {
            // 注册表里的数值可能是 CFNumber 也可能是 CFBoolean，统一按 NSNumber 读取
            func number(_ key: String) -> NSNumber? {
                IORegistryEntryCreateCFProperty(battery, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? NSNumber
            }
            let design = number("DesignCapacity")?.intValue
            let rawMax = number("AppleRawMaxCapacity")?.intValue
            let maxCap = number("MaxCapacity")?.intValue
            if let design, design > 0, let capacity = rawMax ?? maxCap, capacity > 0 {
                next.healthPercent = min(100, Int((Double(capacity) / Double(design) * 100).rounded()))
            }
            next.cycleCount = number("CycleCount")?.intValue
            next.isFull = number("FullyCharged")?.boolValue ?? false
            if let amperage = number("InstantAmperage")?.intValue, let voltage = number("Voltage")?.intValue, voltage > 0 {
                let watts = abs(Double(amperage)) * Double(voltage) / 1_000_000.0   // mA × mV → W
                next.watts = (watts * 10).rounded() / 10
            } else {
                next.watts = nil
            }
            IOObjectRelease(battery)
        }
        metrics = next
    }
}
