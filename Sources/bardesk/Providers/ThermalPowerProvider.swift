import Foundation

// MARK: - 温度

/// SoC 温度采集器：主用 IOHIDEventSystem 的 Apple Silicon PMU 传感器，
/// 全部不可读时依次回退 AppleSMC 温度键与系统热压力。
///
/// 分区名（皮肤 B 的分区温控）：AppleSMC 里三个集群的温度键都对得上时用 CPU-P / CPU-E / GPU / PMU / SSD，
/// 对不上就保留 IOHID 的原始家族名（规则与出处见 ThermalZones）。
final class ThermalProvider: MetricProvider {
    let kind: MetricKind = .thermal
    let interval: TimeInterval

    private(set) var metrics = ThermalMetrics()
    private let smc = AppleSMCClient.shared
    /// 键表里与分区有关的键；启动后枚举一次（采样在后台串行队列上跑，不会卡主线程）
    private var clusterKeys: [String: [String]]?
    /// 枚举失败的重试次数上限，避免每秒都去开关连接
    private var discoveryAttempts = 0
    /// 最近一次记进日志的分区名；名字集合变了才再记一次（IOHID 的读数会比 SMC 晚到几秒，PMU 可能后出现）
    private var loggedZoneIDs: [String]?
    private var loggedFallback = false
    /// 对比与回归用：BARDESK_THERMAL_ZONES=off 强制走原始家族名
    private let zonesDisabled = ProcessInfo.processInfo.environment["BARDESK_THERMAL_ZONES"] == "off"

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
        let raw = Self.channels(from: sensors)
        if !soc.isEmpty {
            // IOHID 线程刚启动的首几次采样可能还没有事件，此时自然落入下方回退
            next.source = .hid
            next.sensorCount = soc.count
            next.socCelsius = Self.round1(soc.map(\.celsius).reduce(0, +) / Double(soc.count))
            next.socPeakCelsius = Self.round1(soc.map(\.celsius).max() ?? 0)
            next.channels = raw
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
        // 设计板 02 / 04 的分区名。PMU 取 IOHID 里最热的 PMU 家族均温，SSD 优先用 NAND 的读数
        if !zonesDisabled {
            let pmu = raw.filter { $0.id.hasPrefix("PMU") }.map(\.celsius).max()
            let nand = raw.first { $0.id.hasPrefix("NAND") }?.celsius
            if let zoned = zonedChannels(pmu: pmu, nand: nand) {
                next.channels = zoned
            }
        }
        metrics = next
    }

    /// 读三个集群的温度键；键表对不上或读数无效时返回 nil
    private func zonedChannels(pmu: Double?, nand: Double?) -> [ThermalChannel]? {
        guard let keys = discoverClusterKeys(), ThermalZones.hasAllClusters(keys) else { return nil }
        var values: [String: Double] = [:]
        for list in keys.values {
            for key in list {
                if let value = smc.read(key), value.type == "flt ", let number = value.number {
                    values[key] = number
                }
            }
        }
        let result = ThermalZones.channels(clusterKeys: keys, values: values, pmuCelsius: pmu, ssdCelsius: nand)
        let ids = result?.map(\.id)
        if ids != loggedZoneIDs {
            loggedZoneIDs = ids
            if let result {
                Log.info("thermal zones named: " + result.map { "\($0.id)=\($0.celsius)" }.joined(separator: " "))
            }
        }
        if result == nil, !loggedFallback {
            loggedFallback = true
            Log.info("thermal zones: cluster readings unavailable, keeping raw family names")
        }
        return result
    }

    /// 枚举一次键表，挑出 Tp / Te / Tg / TH0 开头的键；最多试 3 次
    private func discoverClusterKeys() -> [String: [String]]? {
        if let clusterKeys { return clusterKeys }
        guard discoveryAttempts < 3 else { return nil }
        discoveryAttempts += 1
        guard smc.open(), let count = smc.keyCount() else { return nil }
        var names: [String] = []
        for index in 0..<count {
            if let name = smc.keyName(at: index) { names.append(name) }
        }
        let found = ThermalZones.clusterKeys(from: names)
        Log.info("thermal zone keys: Tp=\(found["Tp"]?.count ?? 0) Te=\(found["Te"]?.count ?? 0) Tg=\(found["Tg"]?.count ?? 0) TH0=\(found[ThermalZones.ssdPrefix]?.count ?? 0) (of \(count) keys)")
        clusterKeys = found
        return found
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
