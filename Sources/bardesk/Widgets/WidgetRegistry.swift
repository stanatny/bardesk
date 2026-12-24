import Foundation
import CoreGraphics

/// 内置组件 ID（持久化值，rawValue 不可改名）
enum WidgetID: String, CaseIterable, Codable, Identifiable, Hashable {
    case clock
    case cpu
    case memory
    case network
    case disk
    case gpu
    case battery
    case aiQuota
    case thermalPower   // 温控与功耗的统一组件
    case power          // 旧功耗走势 ID；运行时归并到 thermalPower
    case thermal        // 旧配置兼容 ID；运行时归并到 thermalPower

    var id: String { rawValue }

    /// 旧温控和功耗组件保留解码能力，但不再作为可选目录项重复出现。
    static let allCases: [WidgetID] = [.clock, .cpu, .memory, .network, .disk, .gpu, .battery, .thermalPower, .aiQuota]

    var canonical: WidgetID { self == .thermal || self == .power ? .thermalPower : self }

    /// 合并别名时保留第一次出现的位置。
    static func canonicalList(_ widgets: [WidgetID]) -> [WidgetID] {
        var seen = Set<WidgetID>()
        return widgets.map(\.canonical).filter { seen.insert($0).inserted }
    }

    /// 旧组件与新组件都设置列宽时保留较宽的一项。
    static func canonicalSpans(_ spans: [WidgetID: Int]) -> [WidgetID: Int] {
        spans.reduce(into: [:]) { result, entry in
            let id = entry.key.canonical
            if (1...2).contains(entry.value) {
                result[id] = max(result[id] ?? 1, entry.value)
            }
        }
    }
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
    let defaultSpan: Int      // 默认占格；用户可在偏好里固定为 1 或 2 列
    /// 窄格用的短标题与皮肤 A 的短代号；为空表示沿用完整的
    var compactTitle: L10nKey? = nil
    var codeDialCompact: String? = nil

    /// 低于这个列宽（点）就用短标题：设计板 05 的 6 列（每列 320）写「图形 GPU / 温控功耗 TDP」，
    /// 设计板 01 的 5 个组件（每列 384）写全称
    static let narrowColumnWidth: CGFloat = 340

    func title(_ l10n: L10nTable, narrow: Bool) -> String {
        l10n.t(narrow ? (compactTitle ?? title) : title)
    }

    func code(for skin: Skin, narrow: Bool = false) -> String {
        skin == .dial ? (narrow ? (codeDialCompact ?? codeDial) : codeDial) : codeMatrix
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
                         codeDial: "MEMORY", codeMatrix: "RAM", metrics: [.memory], defaultSpan: 1, codeDialCompact: "RAM"),
        WidgetDescriptor(id: .network, title: .networkTitle, summary: .networkSummary,
                         codeDial: "NETWORK", codeMatrix: "NET", metrics: [.network], defaultSpan: 1, codeDialCompact: "NET"),
        WidgetDescriptor(id: .disk, title: .diskTitle, summary: .diskSummary,
                         codeDial: "DISK", codeMatrix: "SSD", metrics: [.disk], defaultSpan: 1),
        WidgetDescriptor(id: .gpu, title: .gpuTitle, summary: .gpuSummary,
                         codeDial: "GPU", codeMatrix: "GPU", metrics: [.gpu], defaultSpan: 1, compactTitle: .gpuShortTitle),
        WidgetDescriptor(id: .battery, title: .batteryTitle, summary: .batterySummary,
                         codeDial: "BATTERY", codeMatrix: "BAT", metrics: [.battery], defaultSpan: 1, codeDialCompact: "BAT"),
        WidgetDescriptor(id: .thermalPower, title: .thermalPowerTitle, summary: .thermalPowerSummary,
                         codeDial: "THERMALS", codeMatrix: "TDP", metrics: [.thermal, .power, .fan], defaultSpan: 1,
                         compactTitle: .thermalPowerShortTitle, codeDialCompact: "TDP"),
        WidgetDescriptor(id: .aiQuota, title: .quotaTitle, summary: .quotaSummary,
                         codeDial: "AI", codeMatrix: "AI", metrics: [], defaultSpan: 2),
    ]

    static let byID: [WidgetID: WidgetDescriptor] = {
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    }()

    static func descriptor(_ id: WidgetID) -> WidgetDescriptor {
        byID[id.canonical] ?? all[0]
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
