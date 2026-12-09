import Foundation

/// 内置组件 ID（持久化值，rawValue 不可改名）
enum WidgetID: String, CaseIterable, Codable, Identifiable, Hashable {
    case clock
    case cpu
    case memory
    case network
    case disk
    case gpu
    case battery
    case thermalPower   // 功耗与温度合并态（窄副屏推荐）
    case power          // 整机功耗独立态（宽屏推荐）
    case thermal        // 温度与风扇独立态（宽屏推荐）

    var id: String { rawValue }
}

/// 组件描述：声明固定 id、中英文标题与代号、依赖的数据源与默认列宽；
/// 皮肤 A / 皮肤 B 各自提供原生渲染，注册表不关心具体绘制。
struct WidgetDescriptor {
    let id: WidgetID
    let title: L10nKey
    let summary: L10nKey
    let codeDial: String      // 皮肤 A 标题右侧代号
    let codeMatrix: String    // 皮肤 B 标题右侧代号
    let metrics: Set<MetricKind>
    let defaultSpan: Int      // 建议占格（1 格；可在偏好里改为跨 2 列）

    func code(for skin: Skin) -> String {
        skin == .dial ? codeDial : codeMatrix
    }
}

/// 全局组件注册表：新增组件只需在这里登记，再在两套皮肤里实现渲染
enum WidgetRegistry {
    static let all: [WidgetDescriptor] = [
        WidgetDescriptor(id: .clock, title: .clockTitle, summary: .clockSummary,
                         codeDial: "LOCAL", codeMatrix: "24H", metrics: [], defaultSpan: 1),
        WidgetDescriptor(id: .cpu, title: .cpuTitle, summary: .cpuSummary,
                         codeDial: "CPU", codeMatrix: "CPU", metrics: [.cpu], defaultSpan: 1),
        WidgetDescriptor(id: .memory, title: .memoryTitle, summary: .memorySummary,
                         codeDial: "MEMORY", codeMatrix: "RAM", metrics: [.memory], defaultSpan: 1),
        WidgetDescriptor(id: .network, title: .networkTitle, summary: .networkSummary,
                         codeDial: "NETWORK", codeMatrix: "NET", metrics: [.network], defaultSpan: 1),
        WidgetDescriptor(id: .disk, title: .diskTitle, summary: .diskSummary,
                         codeDial: "DISK", codeMatrix: "SSD", metrics: [.disk], defaultSpan: 1),
        WidgetDescriptor(id: .gpu, title: .gpuTitle, summary: .gpuSummary,
                         codeDial: "GPU", codeMatrix: "GPU", metrics: [.gpu], defaultSpan: 1),
        WidgetDescriptor(id: .battery, title: .batteryTitle, summary: .batterySummary,
                         codeDial: "BATTERY", codeMatrix: "BAT", metrics: [.battery], defaultSpan: 1),
        WidgetDescriptor(id: .thermalPower, title: .thermalPowerTitle, summary: .thermalPowerSummary,
                         codeDial: "THERMALS", codeMatrix: "TDP", metrics: [.thermal, .power, .fan], defaultSpan: 1),
        WidgetDescriptor(id: .power, title: .powerTitle, summary: .powerSummary,
                         codeDial: "POWER", codeMatrix: "PWR", metrics: [.power], defaultSpan: 1),
        WidgetDescriptor(id: .thermal, title: .thermalTitle, summary: .thermalSummary,
                         codeDial: "THERMAL", codeMatrix: "THM", metrics: [.thermal, .fan], defaultSpan: 1),
    ]

    static let byID: [WidgetID: WidgetDescriptor] = {
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    }()

    static func descriptor(_ id: WidgetID) -> WidgetDescriptor {
        byID[id] ?? all[0]
    }

    /// 一组组件共同需要的数据源
    static func requiredMetrics(for widgets: [WidgetID]) -> Set<MetricKind> {
        var kinds = Set<MetricKind>()
        for id in widgets {
            kinds.formUnion(descriptor(id).metrics)
        }
        return kinds
    }
}
