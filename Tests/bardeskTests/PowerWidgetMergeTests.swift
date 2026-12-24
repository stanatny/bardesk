import Foundation
import Testing
@testable import bardesk

@Suite("功耗走势归入统一温控卡片")
struct PowerWidgetMergeTests {
    private func decode(_ json: String) throws -> DisplayProfile {
        try JSONDecoder().decode(DisplayProfile.self, from: Data(json.utf8))
    }

    @Test("旧版只开启功耗时迁到统一卡片，并保留目录位置、强制显示和跨列")
    func powerOnlyProfileMigrates() throws {
        let profile = try decode(#"{"customLayout":true,"gridColumns":7,"gridRows":1,"enabledWidgets":["clock","power","cpu"],"widgetOrder":["clock","power","memory","cpu"],"forcedWidgets":["power"],"widgetSpans":{"power":2}}"#)
        #expect(profile.enabledWidgets == [.clock, .thermalPower, .cpu])
        #expect(profile.widgetOrder == [.clock, .thermalPower, .memory, .cpu])
        #expect(profile.forcedWidgets == [.thermalPower])
        #expect(profile.widgetSpans == [.thermalPower: 2])
        #expect(profile.gridColumns == 7 && profile.gridRows == 1)
        #expect(profile.effectiveWidgets(layout: .regular, hasBattery: true) == [.clock, .thermalPower, .cpu])
        #expect(try decode(String(decoding: JSONEncoder().encode(profile), as: UTF8.self)) == profile)
    }

    @Test("任一旧卡片启用则统一卡片启用，首次位置与较宽列宽不丢失")
    func mixedEnabledAndDisabledAliasesMigrate() throws {
        let powerEnabled = try decode(#"{"customLayout":true,"enabledWidgets":["power","cpu"],"widgetOrder":["power","cpu","thermalPower"],"widgetSpans":{"power":1,"thermalPower":2},"forcedWidgets":["power","thermal"]}"#)
        #expect(powerEnabled.enabledWidgets == [.thermalPower, .cpu])
        #expect(powerEnabled.editableWidgets(layout: .regular).prefix(2) == [.thermalPower, .cpu])
        #expect(powerEnabled.widgetSpans == [.thermalPower: 2])
        #expect(powerEnabled.forcedWidgets == [.thermalPower])

        let thermalEnabled = try decode(#"{"customLayout":true,"enabledWidgets":["cpu","thermalPower"],"widgetOrder":["cpu","thermalPower","power"],"widgetSpans":{"power":2,"thermalPower":1}}"#)
        #expect(thermalEnabled.enabledWidgets == [.cpu, .thermalPower])
        #expect(thermalEnabled.widgetOrder == [.cpu, .thermalPower])
        #expect(thermalEnabled.widgetSpans == [.thermalPower: 2])

        let bothEnabled = try decode(#"{"customLayout":true,"enabledWidgets":["power","cpu","thermalPower","thermal","memory"],"widgetOrder":["power","cpu","thermalPower","thermal","memory"],"widgetSpans":{"power":2,"thermal":1,"thermalPower":2}}"#)
        #expect(bothEnabled.enabledWidgets == [.thermalPower, .cpu, .memory])
        #expect(bothEnabled.widgetOrder == [.thermalPower, .cpu, .memory])
        #expect(bothEnabled.widgetSpans == [.thermalPower: 2])
    }

    @Test("两张旧卡片均停用时不会擅自开启，仍可从原位置重新添加")
    func disabledAliasesStayDisabled() throws {
        var profile = try decode(#"{"customLayout":true,"enabledWidgets":["clock"],"widgetOrder":["clock","power","cpu","thermalPower"],"widgetSpans":{"power":2}}"#)
        #expect(profile.orderedWidgets(layout: .regular) == [.clock])
        let catalog = profile.editableWidgets(layout: .regular)
        #expect(catalog.count == WidgetID.allCases.count)
        #expect(catalog.prefix(3) == [.clock, .thermalPower, .cpu])
        #expect(catalog.filter { $0 == .thermalPower }.count == 1)
        profile.enableWidget(.power, layout: .regular)
        #expect(profile.enabledWidgets == [.clock, .thermalPower])
        #expect(profile.widgetSpans == [.thermalPower: 2])
        #expect(profile.editableWidgets(layout: .regular) == catalog)
        let disabled = profile.disableWidget(.power, layout: .regular)
        #expect(disabled)
        #expect(profile.enabledWidgets == [.clock])
        #expect(profile.widgetSpans.isEmpty)
        #expect(profile.editableWidgets(layout: .regular) == catalog)

        let allDisabled = try decode(#"{"customLayout":true,"enabledWidgets":[],"widgetOrder":["power","thermalPower","cpu"]}"#)
        #expect(allDisabled.orderedWidgets(layout: .regular).isEmpty)
        #expect(allDisabled.editableWidgets(layout: .regular).first == .thermalPower)
    }

    @Test("运行时旧 ID 赋值和编辑仍归并，不会复活第二张功耗卡片")
    func liveEditsRemainCanonical() {
        var profile = DisplayProfile()
        profile.customLayout = true
        profile.enabledWidgets = [.power, .clock, .thermalPower, .thermal]
        profile.widgetOrder = [.power, .cpu, .thermalPower, .clock]
        profile.forcedWidgets = [.power, .thermal, .thermalPower]
        profile.widgetSpans = [.power: 2, .thermalPower: 1, .thermal: 2]
        #expect(profile.enabledWidgets == [.thermalPower, .clock])
        #expect(profile.widgetOrder == [.thermalPower, .cpu, .clock])
        #expect(profile.forcedWidgets == [.thermalPower])
        #expect(profile.widgetSpans == [.thermalPower: 2])
        profile.enableWidget(.power, layout: .regular)
        #expect(profile.enabledWidgets == [.thermalPower, .clock])
        let disabled = profile.disableWidget(.power, layout: .regular)
        #expect(disabled)
        #expect(profile.enabledWidgets == [.clock])
        #expect(profile.forcedWidgets.isEmpty)
        #expect(profile.widgetSpans.isEmpty)
        profile.enableWidget(.thermal, layout: .regular)
        profile.enableWidget(.thermalPower, layout: .regular)
        #expect(profile.enabledWidgets == [.thermalPower, .clock])
    }

    @Test("预设和默认宽屏保持八项，编辑目录可选 AI 额度，指标订阅只保留一组功耗")
    func defaultsCatalogAndSamplingUseUnifiedIdentity() throws {
        let expected: [WidgetID] = [.clock, .cpu, .memory, .network, .disk, .gpu, .battery, .thermalPower]
        #expect(LayoutPreset.wide4x2.widgets == expected)
        #expect(DisplayProfile.defaultWidgets(for: .regular) == expected)
        #expect(WidgetID.allCases == expected + [.aiQuota])
        #expect(WidgetRegistry.all.map(\.id) == expected + [.aiQuota])
        for preset in LayoutPreset.allCases {
            #expect(Set(preset.widgets).count == preset.widgets.count)
            #expect(!preset.widgets.contains(.power))
            #expect(!preset.widgets.contains(.thermal))
        }
        let oldPreset = try decode(#"{"preset":"wide4x2","enabledWidgets":["clock","cpu","memory","network","disk","gpu","battery","power","thermalPower"]}"#)
        #expect(oldPreset.enabledWidgets == expected)
        #expect(oldPreset.selectedPreset(layout: .regular) == .wide4x2)
        #expect(WidgetRegistry.descriptor(.power).id == .thermalPower)
        #expect(WidgetRegistry.descriptor(.power).metrics == [.thermal, .power, .fan])
        #expect(WidgetRegistry.requiredMetrics(for: [.power, .thermalPower, .thermal]) == [.thermal, .power, .fan])
    }

    @Test("统一卡默认一列，旧配置不扩大且用户显式一列或两列仍保存")
    func unifiedCardDefaultWidthAndExplicitOverride() throws {
        let profile = try decode(#"{"customLayout":true,"gridColumns":7,"gridRows":1,"enabledWidgets":["cpu","gpu","memory","network","disk","power","thermalPower"]}"#)
        #expect(WidgetRegistry.descriptor(.thermalPower).defaultSpan == 1)
        #expect(profile.widgetSpans.isEmpty)
        let grid = GridLayoutEngine.resolve(widgets: profile.orderedWidgets(layout: .compact), layout: .compact,
                                            columns: profile.gridColumns, rows: profile.gridRows,
                                            spans: profile.widgetSpans, canvas: CGSize(width: 1920, height: 480))
        #expect(grid.columns == 7 && grid.rows == 1)
        #expect(grid.overflow.isEmpty)
        #expect(grid.placements.count == 6)
        #expect(grid.placements.last?.widget == .thermalPower)
        #expect(grid.placements.last?.span == 1)
        #expect(grid.placements.reduce(0) { $0 + $1.span } == 6)
        let automatic = GridLayoutEngine.resolve(widgets: profile.orderedWidgets(layout: .compact), layout: .compact,
                                                 columns: 0, rows: 0, spans: profile.widgetSpans,
                                                 canvas: CGSize(width: 1920, height: 480))
        #expect(automatic.columns == 6 && automatic.rows == 1)
        #expect(automatic.overflow.isEmpty)
        #expect(automatic.placements.last?.span == 1)

        var explicit = try decode(#"{"customLayout":true,"gridColumns":7,"gridRows":1,"enabledWidgets":["cpu","power"],"widgetSpans":{"power":1,"thermalPower":1}}"#)
        #expect(explicit.widgetSpans == [.thermalPower: 1])
        let single = GridLayoutEngine.resolve(widgets: explicit.orderedWidgets(layout: .compact), layout: .compact,
                                              columns: explicit.gridColumns, rows: explicit.gridRows,
                                              spans: explicit.widgetSpans, canvas: CGSize(width: 1920, height: 480))
        #expect(single.placements.last?.span == 1)
        explicit.widgetSpans = [.thermalPower: 1]
        #expect(explicit.widgetSpans[.thermalPower] == 1)
        #expect(try decode(String(decoding: JSONEncoder().encode(explicit), as: UTF8.self)) == explicit)

        explicit.widgetSpans = [.power: 1, .thermalPower: 2]
        #expect(explicit.widgetSpans == [.thermalPower: 2])
        #expect(try decode(String(decoding: JSONEncoder().encode(explicit), as: UTF8.self)) == explicit)
        let double = GridLayoutEngine.resolve(widgets: explicit.orderedWidgets(layout: .compact), layout: .compact,
                                              columns: explicit.gridColumns, rows: explicit.gridRows,
                                              spans: explicit.widgetSpans, canvas: CGSize(width: 1920, height: 480))
        #expect(double.columns == 7 && double.rows == 1)
        #expect(double.placements.last?.span == 2)
        #expect(double.overflow.isEmpty)
        let explicitAutomatic = GridLayoutEngine.resolve(widgets: explicit.orderedWidgets(layout: .compact), layout: .compact,
                                                        columns: 0, rows: 0, spans: explicit.widgetSpans,
                                                        canvas: CGSize(width: 1920, height: 480))
        #expect(explicitAutomatic.columns == 3 && explicitAutomatic.rows == 1)
        #expect(explicitAutomatic.placements.last?.span == 2)
    }
}
