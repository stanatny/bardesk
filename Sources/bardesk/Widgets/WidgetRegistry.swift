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
    /// 窄格用的短标题与皮肤 A 的短代号；为空表示沿用完整的
    var compactTitle: L10nKey? = nil
    var codeDialCompact: String? = nil
    /// 这个组件第一次出现的版本（nil = v0.1 就有）。标题旁的「新增」徽标只在同一个小版本里显示
    var addedIn: String? = nil

    /// 低于这个列宽（点）就用短标题：设计板 05 的 6 列（每列 320）写「图形 GPU / 温控功耗 TDP」，
    /// 设计板 01 的 5 个组件（每列 384）写全称
    static let narrowColumnWidth: CGFloat = 340

    func title(_ l10n: L10nTable, narrow: Bool) -> String {
        l10n.t(narrow ? (compactTitle ?? title) : title)
    }

    func code(for skin: Skin, narrow: Bool = false) -> String {
        skin == .dial ? (narrow ? (codeDialCompact ?? codeDial) : codeDial) : codeMatrix
    }

    /// 标题旁的徽标（设计板 01–04）：
    /// 宽屏给 v0.2 新增的组件标「v0.2 NEW / NEW」；
    /// 长条屏给图形与电池标「新增」，给温控一族标「合并 / 独立」；v0.1 就有的组件不标。
    func badge(_ l10n: L10nTable, skin: Skin, regular: Bool) -> (text: String, tint: WidgetBadge.Tint)? {
        let isNew = addedIn.map { AppVersion.isSameMinor(as: $0) } ?? false
        if regular {
            guard isNew, let addedIn else { return nil }
            return (skin == .dial ? "v\(addedIn) NEW" : "NEW", .accent)
        }
        switch id {
        case .gpu, .battery:
            return isNew ? (l10n.t(.badgeNew), .neutral) : nil
        case .thermalPower:
            return (l10n.t(skin == .dial ? .badgeMergedWide : .badgeMerged), .merged)
        case .power, .thermal:
            return (l10n.t(skin == .dial ? .badgeStandaloneWide : .badgeStandalone), .standalone)
        default:
            return nil
        }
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
                         codeDial: "GPU", codeMatrix: "GPU", metrics: [.gpu], defaultSpan: 1, compactTitle: .gpuShortTitle, addedIn: "0.2"),
        WidgetDescriptor(id: .battery, title: .batteryTitle, summary: .batterySummary,
                         codeDial: "BATTERY", codeMatrix: "BAT", metrics: [.battery], defaultSpan: 1, codeDialCompact: "BAT", addedIn: "0.2"),
        WidgetDescriptor(id: .thermalPower, title: .thermalPowerTitle, summary: .thermalPowerSummary,
                         codeDial: "THERMALS", codeMatrix: "TDP", metrics: [.thermal, .power, .fan], defaultSpan: 1,
                         compactTitle: .thermalPowerShortTitle, codeDialCompact: "TDP", addedIn: "0.2"),
        WidgetDescriptor(id: .power, title: .powerTitle, summary: .powerSummary,
                         codeDial: "POWER", codeMatrix: "PWR", metrics: [.power], defaultSpan: 1, codeDialCompact: "PWR", addedIn: "0.2"),
        WidgetDescriptor(id: .thermal, title: .thermalTitle, summary: .thermalSummary,
                         codeDial: "THERMAL", codeMatrix: "THM", metrics: [.thermal, .fan], defaultSpan: 1, codeDialCompact: "THM", addedIn: "0.2"),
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
