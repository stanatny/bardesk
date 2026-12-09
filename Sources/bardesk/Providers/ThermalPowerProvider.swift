import Foundation

// MARK: - 温度

/// SoC 温度采集器：主用 IOHIDEventSystem 的 Apple Silicon PMU 传感器，
/// 全部不可读时依次回退 AppleSMC 温度键与系统热压力。
final class ThermalProvider: MetricProvider {
    let kind: MetricKind = .thermal
    let interval: TimeInterval

    private(set) var metrics = ThermalMetrics()
    private let smc = AppleSMCClient.shared

    init(interval: TimeInterval) {
        self.interval = interval
    }

    func begin() {
        smc.open()
        IOHIDThermalClient.shared.start(interval: interval)
    }

    func end() {
        IOHIDThermalClient.shared.stop()
    }

    func sample() {
        var next = ThermalMetrics()
        next.pressure = ThermalPressure.from(ProcessInfo.processInfo.thermalState)

        let sensors = IOHIDThermalClient.shared.latest
        let soc = sensors.filter { Self.isSoCSensor($0.name) && (10...120).contains($0.celsius) }
        if !soc.isEmpty {
            // IOHID 线程刚启动的首几次采样可能还没有事件，此时自然落入下方回退
            next.source = .hid
            next.sensorCount = soc.count
            next.socCelsius = Self.round1(soc.map(\.celsius).reduce(0, +) / Double(soc.count))
            next.socPeakCelsius = Self.round1(soc.map(\.celsius).max() ?? 0)
            next.channels = Self.channels(from: sensors)
        } else {
            for key in ["Tp09", "Tp01", "Tg05"] {
                if let value = smc.readNumber(key), (10...150).contains(value) {
                    next.source = .smc
                    next.sensorCount = 1
                    next.socCelsius = Self.round1(value)
                    next.socPeakCelsius = Self.round1(value)
                    break
                }
            }
            if next.socCelsius == nil {
                next.source = .thermalState
            }
        }
        metrics = next
    }

    static func isSoCSensor(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("tdie") || lower.contains("soc mtr")
    }

    /// 传感器家族：去掉末尾的传感器编号与多余空白。编号只出现在最后一个词上，
    /// 如 "PMU2 tdie10" → "PMU2 tdie"（保留 PMU2 里的 2）、"PMU tdie2" → "PMU tdie"。
    static func family(of name: String) -> String {
        var tokens = name.split(separator: " ").map(String.init)
        guard let last = tokens.last else { return name }
        tokens[tokens.count - 1] = String(last.reversed().drop { $0.isNumber }.reversed())
        return tokens.joined(separator: " ")
    }

    /// 家族短标签（≤ 6 字符，供 LED 矩阵左列使用）：前缀 + 类型首字母，
    /// 如 "PMU tdie" → "PMU-D"、"PMU tdev" → "PMU-V"、"NAND CH temp" → "NAND-T"、"SOC MTR" → "SOC-M"
    static func channelLabel(family: String) -> String {
        let parts = family.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard let first = parts.first else { return "SOC" }
        let kind = parts.dropFirst().first { $0.lowercased().hasPrefix("t") } ?? parts.last ?? ""
        // 类型缩写：tdie = 芯片结温 → D，tdev = 器件温度 → V，其余取首字母（temp → T，mtr → M）
        let initial: String
        switch kind.lowercased() {
        case "tdie": initial = "D"
        case "tdev": initial = "V"
        default: initial = kind.first.map { String($0).uppercased() } ?? "T"
        }
        return String((first + "-" + initial).prefix(6)).uppercased()
    }

    /// 分区均温：按家族聚合，按温度降序取前 5 路（排除校准值 tcal）
    static func channels(from sensors: [ThermalSensorReading]) -> [ThermalChannel] {
        var groups: [String: [Double]] = [:]
        for sensor in sensors where !sensor.name.lowercased().contains("tcal") && (10...150).contains(sensor.celsius) {
            groups[family(of: sensor.name), default: []].append(sensor.celsius)
        }
        return groups
            .map { ThermalChannel(id: channelLabel(family: $0.key), celsius: round1($0.value.reduce(0, +) / Double($0.value.count))) }
            .sorted { $0.celsius > $1.celsius }
            .prefix(5)
            .map { $0 } as [ThermalChannel]
    }

    fileprivate static func round1(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }
}

// MARK: - 整机功耗

/// 整机功耗采集器：AppleSMC PSTR（主力）→ PDTR（回退），并维护 30 秒走势
final class PowerProvider: MetricProvider {
    let kind: MetricKind = .power
    let interval: TimeInterval

    private(set) var metrics = PowerMetrics()
    private var history = PowerHistory()

    init(interval: TimeInterval) {
        self.interval = interval
    }

    func begin() {
        AppleSMCClient.shared.open()
    }

    func sample() {
        let smc = AppleSMCClient.shared
        let now = ProcessInfo.processInfo.systemUptime
        var next = PowerMetrics()
        var watts = smc.readNumber("PSTR")
        if watts == nil {
            watts = smc.readNumber("PDTR")
            next.usesFallback = watts != nil
        }
        if let watts, watts.isFinite, watts >= 0 {
            let rounded = (watts * 10).rounded() / 10
            next.watts = rounded
            history.push(time: now, watts: rounded)
        }
        next.history = history.bins(now: now)
        next.peak30s = next.history.filter { $0 > 0 }.max()
        metrics = next
    }
}

// MARK: - 风扇

/// 风扇采集器：FNum（数量）→ F0Ac / F1Ac …（实际转速），F*Mn / F*Mx（范围）。
/// 无风扇机型（如 MacBook Air）标记 hasFan = false，界面展示被动散热。
final class FanProvider: MetricProvider {
    let kind: MetricKind = .fan
    let interval: TimeInterval

    private(set) var metrics = FanMetrics()

    init(interval: TimeInterval) {
        self.interval = interval
    }

    func begin() {
        AppleSMCClient.shared.open()
    }

    func sample() {
        let smc = AppleSMCClient.shared
        var next = FanMetrics()
        next.isAvailable = true
        let count = smc.readNumber("FNum").map { Int($0) } ?? 0
        guard count > 0 else {
            metrics = next
            return
        }
        for i in 0..<min(count, 8) {
            let prefix = "F" + String(i, radix: 16).uppercased()
            guard let rpm = smc.readNumber(prefix + "Ac").map({ Int($0) }), rpm >= 0 else { continue }
            next.rpm.append(rpm)
            next.minRpm.append(smc.readNumber(prefix + "Mn").map { Int($0) } ?? 0)
            next.maxRpm.append(smc.readNumber(prefix + "Mx").map { Int($0) } ?? 0)
        }
        next.hasFan = !next.rpm.isEmpty
        metrics = next
    }
}
