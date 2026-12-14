import Foundation

/// 两种皮肤共享同一段整机功耗历史。首个样本前的补零留白，时间轴始终为 30 秒。
struct PowerTrend: Equatable {
    static let count = 30
    let values: [Double]
    let ceiling: Double
    var firstIndex: Int { Self.count - values.count }

    init(history: [Double], watts: Double?) {
        // 采集失败时，历史分箱可能仍延续上次读数，不能把它标成当前值。
        guard let watts, watts.isFinite, watts >= 0 else {
            values = []
            ceiling = 0
            return
        }
        var bins = Array(history.suffix(Self.count).dropLast())
        if let gap = bins.lastIndex(where: { !$0.isFinite || $0 < 0 }) {
            bins.removeFirst(gap + 1)
        }
        values = Array(bins.drop(while: { $0 == 0 })) + [watts]
        ceiling = max(10, ceil((values.max() ?? 0) / 10) * 10)
    }
}
