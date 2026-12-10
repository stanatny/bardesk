import Foundation

/// 分区温控的名字（设计板 02 / 04 的 CPU-P / CPU-E / GPU / PMU）。
///
/// Apple 没有公开 SMC 温度键的含义。「Tp 是性能核、Te 是能效核、Tg 是图形核心」来自开源工具的逆向归纳，
/// 换一代芯片未必成立。所以规则是：三个集群都读得到有效温度才用这套名字，否则回退到 IOHID 的原始家族名，
/// 不编造对应关系（单硕 2026-12-10 决定采用，D-037）。
enum ThermalZones {
    /// 集群键前缀 → 分区名
    static let clusterNames = ["Tp": "CPU-P", "Te": "CPU-E", "Tg": "GPU"]
    /// 固态硬盘的候选键前缀（IOHID 里没有 NAND 读数时才用）
    static let ssdPrefix = "TH0"
    /// 有效温度范围；集群里低于下限的读数按占位值丢弃（休眠核可能报很低的值）
    static let plausibleRange: ClosedRange<Double> = 1...150

    /// 从键表里挑出用得到的键（保持键表顺序）：三个集群与固态硬盘候选
    static func clusterKeys(from keyNames: [String]) -> [String: [String]] {
        var groups: [String: [String]] = [:]
        for name in keyNames {
            for prefix in clusterNames.keys where name.hasPrefix(prefix) {
                groups[prefix, default: []].append(name)
            }
            if name.hasPrefix(ssdPrefix) {
                groups[ssdPrefix, default: []].append(name)
            }
        }
        return groups
    }

    /// 三个集群键表齐全
    static func hasAllClusters(_ clusterKeys: [String: [String]]) -> Bool {
        clusterNames.keys.allSatisfy { !(clusterKeys[$0] ?? []).isEmpty }
    }

    /// 三个集群都读得到有效温度时，给出固定顺序的分区：CPU-P、CPU-E、GPU，再加上有的 PMU 与 SSD；
    /// 任何一个集群对不上就返回 nil，由调用方回退到原始家族名。每个集群取最高的那一路。
    static func channels(clusterKeys: [String: [String]], values: [String: Double],
                         pmuCelsius: Double?, ssdCelsius: Double?) -> [ThermalChannel]? {
        func hottest(_ prefix: String) -> Double? {
            (clusterKeys[prefix] ?? []).compactMap { values[$0] }.filter { plausibleRange.contains($0) }.max()
        }
        guard let performance = hottest("Tp"), let efficiency = hottest("Te"), let gpu = hottest("Tg") else { return nil }
        var list = [
            ThermalChannel(id: "CPU-P", celsius: rounded(performance)),
            ThermalChannel(id: "CPU-E", celsius: rounded(efficiency)),
            ThermalChannel(id: "GPU", celsius: rounded(gpu)),
        ]
        if let pmuCelsius, plausibleRange.contains(pmuCelsius) {
            list.append(ThermalChannel(id: "PMU", celsius: rounded(pmuCelsius)))
        }
        let ssd = [ssdCelsius, hottest(ssdPrefix)].compactMap { $0 }.first { plausibleRange.contains($0) }
        if let ssd {
            list.append(ThermalChannel(id: "SSD", celsius: rounded(ssd)))
        }
        return list
    }

    private static func rounded(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }
}
