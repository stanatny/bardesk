import AppKit
import Testing
@testable import bardesk

/// 适配档向后兼容解码、自由网格引擎、自定义画布与采集数据模型的单元测试。
/// 使用 Swift Testing（CLT 自带），在只有 Command Line Tools 的环境也能运行：`swift test --disable-xctest`
@Suite("DisplayProfile 向后兼容解码")
struct DisplayProfileDecodingTests {
    @Test("v0.1.2 旧档无损迁移：原字段保留，新增字段取默认")
    func legacyProfileDecodesLosslessly() throws {
        let legacy = #"{"layout":"compact","scale":1.25,"background":"aurora-soft","skin":"matrix"}"#
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(legacy.utf8))

        #expect(profile.layout == .compact)
        #expect(profile.scale == 1.25)
        #expect(profile.background == "aurora-soft")
        #expect(profile.skin == .matrix)
        // 新增字段：默认组件 + 自动网格 + 整屏画布
        #expect(profile.enabledWidgets.isEmpty)
        #expect(profile.customLayout == false)
        #expect(profile.widgetOrder.isEmpty)
        #expect(profile.forcedWidgets.isEmpty)
        #expect(profile.widgetSpans.isEmpty)
        #expect(profile.preset == nil)
        #expect(profile.gridColumns == 0)
        #expect(profile.gridRows == 0)
        #expect(profile.canvas.mode == .fullScreen)
        // 窄屏映射为经典 5 格，宽屏映射为 4×2 全量
        #expect(profile.orderedWidgets(layout: .compact) == [.clock, .cpu, .memory, .network, .disk])
        #expect(profile.orderedWidgets(layout: .regular).count == 8)
    }

    @Test("空对象解码为默认档")
    func emptyObjectDecodesToDefaults() throws {
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data("{}".utf8))
        #expect(profile == DisplayProfile())
    }

    @Test("v0.2.0 适配档编码后再解码保持等价")
    func profileRoundTrip() throws {
        var profile = DisplayProfile()
        profile.enabledWidgets = [.clock, .gpu, .cpu, .thermalPower]
        profile.forcedWidgets = [.battery]
        profile.widgetSpans = [.gpu: 2]
        profile.widgetOrder = [.clock, .gpu, .battery, .cpu, .thermalPower]
        profile.preset = nil
        profile.gridColumns = 3
        profile.gridRows = 2
        profile.canvas.mode = .custom
        profile.canvas.width = 960
        profile.canvas.height = 540
        profile.canvas.anchor = .bottomRight
        profile.canvas.offsetX = -40
        profile.canvas.offsetY = 12
        profile.canvas.cornerRadius = 16

        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(DisplayProfile.self, from: data)
        #expect(decoded == profile)
    }

    @Test("来自更新版本的未知取值逐字段回退，不致整档丢失")
    func unknownValuesFallBackPerField() throws {
        let json = #"{"layout":"holographic","skin":"neon","enabledWidgets":["clock","holo","clock","gpu"],"preset":"ultra","widgetSpans":{"gpu":2,"holo":1},"canvas":{"width":999999,"height":1,"cornerRadius":-9,"anchor":4}}"#
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(json.utf8))

        #expect(profile.layout == .auto)
        #expect(profile.skin == .dial)
        #expect(profile.enabledWidgets == [.clock, .gpu])       // 未知组件丢弃、重复去重
        #expect(profile.preset == nil)
        #expect(profile.widgetSpans == [.gpu: 2])
        #expect(profile.canvas.width == CanvasConfig.widthRange.upperBound)
        #expect(profile.canvas.height == CanvasConfig.heightRange.lowerBound)
        #expect(profile.canvas.cornerRadius == CanvasConfig.radiusRange.lowerBound)
        #expect(profile.canvas.anchor == .center)
    }

    @Test("字段类型损坏时逐字段回退，解码不抛错")
    func malformedFieldsDoNotThrow() throws {
        let json = #"{"scale":"fast","background":42,"enabledWidgets":"clock","gridColumns":"auto"}"#
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(json.utf8))
        #expect(profile.scale == 1.0)
        #expect(profile.background == "nebula")
        #expect(profile.enabledWidgets.isEmpty)
        #expect(profile.gridColumns == 0)
    }

    @Test("台式机自动隐藏电池，用户明确要求时仍显示")
    func batteryAutoHiddenOnDesktopUnlessForced() {
        var profile = DisplayProfile()
        profile.enabledWidgets = [.clock, .gpu, .battery, .cpu]

        #expect(profile.effectiveWidgets(layout: .compact, hasBattery: true) == [.clock, .gpu, .battery, .cpu])
        #expect(profile.effectiveWidgets(layout: .compact, hasBattery: false) == [.clock, .gpu, .cpu])
        // 尚未探测时先按有电池显示，避免启动瞬间闪动
        #expect(profile.effectiveWidgets(layout: .compact, hasBattery: nil).count == 4)

        profile.forcedWidgets = [.battery]
        #expect(profile.effectiveWidgets(layout: .compact, hasBattery: false) == [.clock, .gpu, .battery, .cpu])
    }

    @Test("旧温控组件合并：保留首个位置、启用状态、强制显示与较宽列宽")
    func legacyThermalWidgetsMergeLosslessly() throws {
        let json = #"{"customLayout":true,"enabledWidgets":["cpu","thermal","power","thermalPower","memory"],"widgetOrder":["thermal","clock","power","thermalPower","cpu","memory"],"forcedWidgets":["thermal","thermalPower"],"widgetSpans":{"thermal":2,"thermalPower":1}}"#
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(json.utf8))
        #expect(profile.enabledWidgets == [.cpu, .thermalPower, .memory])
        #expect(profile.widgetOrder == [.thermalPower, .clock, .cpu, .memory])
        #expect(profile.forcedWidgets == [.thermalPower])
        #expect(profile.widgetSpans == [.thermalPower: 2])
        #expect(profile.requiredMetrics(layout: .compact, hasBattery: true) == [.cpu, .memory, .thermal, .power, .fan])
        let restored = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
        #expect(restored == profile)
    }

    @Test("只有旧温控或停用旧温控时仍保留选择与重新启用入口")
    func singleAndDisabledLegacyThermalMigrate() throws {
        let enabled = try JSONDecoder().decode(DisplayProfile.self, from: Data(#"{"enabledWidgets":["thermal"]}"#.utf8))
        #expect(enabled.orderedWidgets(layout: .compact) == [.thermalPower])
        let disabled = try JSONDecoder().decode(DisplayProfile.self, from: Data(#"{"customLayout":true,"enabledWidgets":[],"widgetOrder":["thermal","cpu"],"widgetSpans":{"thermal":2}}"#.utf8))
        #expect(disabled.orderedWidgets(layout: .compact).isEmpty)
        #expect(disabled.editableWidgets(layout: .compact).first == .thermalPower)
        #expect(disabled.widgetSpans[.thermalPower] == 2)
        #expect(disabled.editableWidgets(layout: .compact).count == 8)
        #expect(WidgetRegistry.all.count == 8)
        #expect(WidgetRegistry.descriptor(.thermal).id == .thermalPower)
        #expect(WidgetRegistry.descriptor(.power).id == .thermalPower)
    }

    @Test("运行时旧 ID 同样归并；关闭后可以重新启用且不会重复")
    func runtimeThermalAliasesRemainCanonical() {
        var profile = DisplayProfile()
        profile.enabledWidgets = [.clock, .thermal, .power, .thermalPower]
        profile.widgetOrder = [.thermal, .clock, .thermalPower, .power]
        profile.forcedWidgets = [.thermal, .thermalPower]
        profile.widgetSpans = [.thermal: 2, .thermalPower: 1]
        #expect(profile.enabledWidgets == [.clock, .thermalPower])
        #expect(profile.widgetOrder == [.thermalPower, .clock])
        #expect(profile.forcedWidgets == [.thermalPower])
        #expect(profile.widgetSpans == [.thermalPower: 2])
        profile.enableWidget(.thermal, layout: .compact)
        #expect(profile.enabledWidgets.filter { $0 == .thermalPower }.count == 1)
        let disabled = profile.disableWidget(.thermal, layout: .compact)
        #expect(disabled)
        #expect(!profile.enabledWidgets.contains(.thermalPower))
        #expect(profile.forcedWidgets.isEmpty)
        #expect(profile.widgetSpans.isEmpty)
        profile.enableWidget(.thermalPower, layout: .compact)
        #expect(profile.enabledWidgets.filter { $0 == .thermalPower }.count == 1)
        #expect(!profile.enabledWidgets.contains(.power))
    }

    @Test("数据源集合只包含已启用组件所需的种类")
    func requiredMetricsFollowEnabledWidgets() {
        var profile = DisplayProfile()
        profile.enabledWidgets = [.clock, .cpu]
        #expect(profile.requiredMetrics(layout: .compact, hasBattery: true) == [.cpu])

        profile.enabledWidgets = [.thermalPower]
        #expect(profile.requiredMetrics(layout: .compact, hasBattery: true) == [.thermal, .power, .fan])

        profile.enabledWidgets = [.power, .thermal]
        #expect(profile.requiredMetrics(layout: .compact, hasBattery: true) == [.power, .thermal, .fan])
    }
}

@Suite("组件列表编辑（偏好设置「组件与排版」）")
struct WidgetListEditingTests {
    @Test("自定义编辑目录包含所有组件，关闭后仍能找到并重新启用")
    func disabledWidgetsRemainInCatalog() {
        var profile = DisplayProfile()
        profile.enabledWidgets = LayoutPreset.lite4.widgets
        profile.preset = .lite4
        #expect(profile.editableWidgets(layout: .compact).count == WidgetID.allCases.count)
        #expect(Set(profile.editableWidgets(layout: .compact)) == Set(WidgetID.allCases))

        profile.disableWidget(.cpu, layout: .compact)
        #expect(profile.orderedWidgets(layout: .compact).contains(.cpu) == false)
        #expect(profile.editableWidgets(layout: .compact).contains(.cpu))
        profile.enableWidget(.cpu, layout: .compact)
        #expect(profile.effectiveWidgets(layout: .compact, hasBattery: true).contains(.cpu))
    }

    @Test("关闭组件保留目录原位，保存重开后仍可在原位置加回")
    func togglingPreservesCatalogPositionAndOrder() throws {
        var profile = DisplayProfile()
        profile.enabledWidgets = [.disk, .clock, .cpu, .memory]
        profile.useCustomLayout(layout: .compact)
        let before = profile.editableWidgets(layout: .compact)
        let originalEnabled = profile.enabledWidgets
        profile.disableWidget(.clock, layout: .compact)
        #expect(profile.editableWidgets(layout: .compact) == before)

        var restored = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
        #expect(restored.editableWidgets(layout: .compact) == before)
        restored.enableWidget(.clock, layout: .compact)
        #expect(restored.editableWidgets(layout: .compact) == before)
        #expect(restored.enabledWidgets == originalEnabled)
    }

    @Test("重排启用组件时停用槽位不动，重新启用后沿用当前目录位置")
    func reorderingPreservesDisabledSlots() {
        var profile = DisplayProfile()
        profile.enabledWidgets = [.clock, .cpu, .memory]
        profile.useCustomLayout(layout: .compact)
        profile.disableWidget(.cpu, layout: .compact)
        let disabledSlot = profile.editableWidgets(layout: .compact).firstIndex(of: .cpu)
        profile.moveWidgets(from: IndexSet(integer: 0), to: 2, layout: .compact)
        #expect(profile.enabledWidgets == [.memory, .clock])
        #expect(profile.editableWidgets(layout: .compact).firstIndex(of: .cpu) == disabledSlot)
        #expect(profile.editableWidgets(layout: .compact).filter { profile.enabledWidgets.contains($0) } == profile.enabledWidgets)

        profile.enableWidget(.cpu, layout: .compact)
        #expect(profile.enabledWidgets == [.memory, .cpu, .clock])
        #expect(profile.editableWidgets(layout: .compact).firstIndex(of: .cpu) == disabledSlot)
    }

    @Test("从默认或预设进入 Custom 保留当前组件，重开配置仍选中 Custom")
    func customModeMaterializesAndPersists() throws {
        var profile = DisplayProfile()
        #expect(profile.selectedPreset(layout: .compact) == .classic5)
        profile.useCustomLayout(layout: .compact)
        #expect(profile.enabledWidgets == LayoutPreset.classic5.widgets)
        #expect(profile.customLayout)
        #expect(profile.selectedPreset(layout: .compact) == nil)
        let decoded = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
        #expect(decoded.selectedPreset(layout: .compact) == nil)

        profile.enabledWidgets = LayoutPreset.dev6.widgets
        profile.preset = .dev6
        profile.useCustomLayout(layout: .compact)
        #expect(profile.enabledWidgets == LayoutPreset.dev6.widgets)
        #expect(profile.selectedPreset(layout: .compact) == nil)
    }

    @Test("修改组件或网格后不会误高亮默认预设")
    func editedProfilesDoNotHighlightDefaultPreset() {
        var profile = DisplayProfile()
        profile.disableWidget(.disk, layout: .compact)
        #expect(profile.selectedPreset(layout: .compact) == nil)

        var gridOnly = DisplayProfile()
        gridOnly.gridColumns = 3
        #expect(gridOnly.selectedPreset(layout: .regular) == nil)
    }

    @Test("开启组件时按默认顺序插回原位，布局预设变为自定义")
    func enableInsertsAtCanonicalPosition() {
        var profile = DisplayProfile()
        profile.preset = .lite4
        profile.enabledWidgets = [.clock, .memory]
        profile.enableWidget(.cpu, layout: .compact)
        #expect(profile.enabledWidgets == [.clock, .cpu, .memory])
        #expect(profile.preset == nil)

        profile.enableWidget(.thermal, layout: .compact)      // 默认顺序里排在最后的组件追加到末尾
        #expect(profile.enabledWidgets == [.clock, .cpu, .memory, .thermalPower])
    }

    @Test("在默认组件列表上开启新组件，会先把默认列表落实成显式列表")
    func enableMaterializesDefaultList() {
        var profile = DisplayProfile()
        // 宽屏默认顺序里 GPU 排在存储之后，所以追加到末尾
        profile.enableWidget(.gpu, layout: .compact)
        #expect(profile.enabledWidgets == [.clock, .cpu, .memory, .network, .disk, .gpu])
    }

    @Test("台式机上打开电池即视为用户明确要求显示；关闭后撤销并停止采样")
    func batteryToggleDrivesForcedSet() {
        var profile = DisplayProfile()
        profile.enableWidget(.battery, layout: .compact)
        #expect(profile.forcedWidgets.contains(.battery))
        #expect(profile.effectiveWidgets(layout: .compact, hasBattery: false).contains(.battery))

        // #expect 会多次求值，可变方法要先取出结果再断言
        let disabledBattery = profile.disableWidget(.battery, layout: .compact)
        #expect(disabledBattery)
        #expect(profile.forcedWidgets.isEmpty)
        #expect(profile.effectiveWidgets(layout: .compact, hasBattery: false).contains(.battery) == false)
        #expect(profile.requiredMetrics(layout: .compact, hasBattery: true).contains(.battery) == false)
    }

    @Test("关闭组件同时清掉它的跨列设置")
    func disableClearsSpan() {
        var profile = DisplayProfile()
        profile.enabledWidgets = [.clock, .cpu, .memory]
        profile.widgetSpans = [.cpu: 2]
        let disabledCPU = profile.disableWidget(.cpu, layout: .compact)
        #expect(disabledCPU)
        #expect(profile.widgetSpans.isEmpty)
    }

    @Test("允许关闭最后一个组件；关闭不存在的组件不做任何改动")
    func canDisableLastButMissingWidgetDoesNotMutate() {
        var profile = DisplayProfile()
        profile.enabledWidgets = [.clock]
        let disabledLast = profile.disableWidget(.clock, layout: .compact)
        #expect(disabledLast)
        #expect(profile.enabledWidgets.isEmpty)
        #expect(profile.customLayout)
        #expect(profile.orderedWidgets(layout: .compact).isEmpty)
        #expect(profile.preset == nil)

        var untouched = DisplayProfile()
        untouched.preset = .lite4
        let disabledMissing = untouched.disableWidget(.gpu, layout: .compact)
        #expect(disabledMissing == false)
        #expect(untouched.preset == .lite4)
        #expect(untouched.enabledWidgets.isEmpty)
    }

    @Test("全部关闭的 Custom 档重启后仍为空，且可只开启任意一个组件")
    func emptyCustomLayoutPersistsAndCanBeReenabled() throws {
        var profile = DisplayProfile()
        profile.useCustomLayout(layout: .compact)
        for id in profile.orderedWidgets(layout: .compact) {
            profile.disableWidget(id, layout: .compact)
        }
        #expect(profile.requiredMetrics(layout: .compact, hasBattery: true).isEmpty)

        var restored = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
        #expect(restored.customLayout)
        #expect(restored.orderedWidgets(layout: .compact).isEmpty)
        #expect(restored.orderedWidgets(layout: .regular).isEmpty)
        #expect(restored.selectedPreset(layout: .compact) == nil)
        #expect(Set(restored.editableWidgets(layout: .compact)) == Set(WidgetID.allCases))
        restored.enableWidget(.gpu, layout: .compact)
        #expect(restored.orderedWidgets(layout: .compact) == [.gpu])
        #expect(restored.requiredMetrics(layout: .compact, hasBattery: true) == [.gpu])
    }

    @Test("拖拽排序与方向箭头都作用在显式列表上，并取消预设")
    func reorderMovesAndSwaps() {
        var profile = DisplayProfile()
        profile.moveWidgets(from: IndexSet(integer: 0), to: 3, layout: .compact)
        #expect(profile.enabledWidgets == [.cpu, .memory, .clock, .network, .disk])

        profile.swapWidgets(4, 0, layout: .compact)      // 存储与处理器互换
        #expect(profile.enabledWidgets == [.disk, .memory, .clock, .network, .cpu])

        // 越界下标不改动列表
        let before = profile.enabledWidgets
        profile.swapWidgets(0, 9, layout: .compact)
        profile.moveWidgets(from: IndexSet(integer: 9), to: 0, layout: .compact)
        #expect(profile.enabledWidgets == before)
    }
}

@Suite("自由网格引擎")
struct GridLayoutEngineTests {
    private let strip = CGSize(width: 1920, height: 480)
    private let wide = CGSize(width: 1728, height: 1117)

    @Test("窄副屏：单行、列数按默认跨列计算，时钟是普通单元格")
    func stripGridIsSingleRowWithoutHero() {
        let grid = GridLayoutEngine.resolve(widgets: [.clock, .cpu, .gpu, .memory, .thermalPower, .network],
                                            layout: .compact, columns: 0, rows: 0, spans: [:], canvas: strip)
        #expect(grid.columns == 7)
        #expect(grid.rows == 1)
        #expect(grid.heroClock == false)
        #expect(grid.placements.map(\.widget) == [.clock, .cpu, .gpu, .memory, .thermalPower, .network])
        #expect(grid.placements.map(\.column) == [0, 1, 2, 3, 4, 6])
        #expect(grid.density == .full)
    }

    @Test("宽屏：时钟独占页首，其余按 4 列排布")
    func wideGridPutsClockInHero() {
        let widgets = DisplayProfile.defaultWidgets(for: .regular)
        let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .regular, columns: 0, rows: 0, spans: [:], canvas: wide)
        #expect(grid.heroClock)
        #expect(grid.columns == 4)
        #expect(grid.rows == 2)
        #expect(grid.placements.count == 7)
        #expect(grid.placements.contains { $0.widget == .clock } == false)
        #expect(grid.placements.first { $0.widget == .gpu }?.row == 1)
        #expect(grid.placements.first { $0.widget == .thermalPower }?.column == 2)
    }

    @Test("宽屏 5 个组件排成 3+2 而不是 4 列留 3 个空位；6 个排 3×3")
    func wideGridBalancesColumns() {
        let five = GridLayoutEngine.resolve(widgets: [.cpu, .memory, .network, .disk, .gpu],
                                            layout: .regular, columns: 0, rows: 0, spans: [:], canvas: wide)
        #expect(five.columns == 3)
        #expect(five.rows == 2)
        #expect(five.placements[4].column == 1)     // 第 5 个落在第二行第 2 列

        let six = GridLayoutEngine.resolve(widgets: [.cpu, .memory, .network, .disk, .gpu, .battery],
                                           layout: .regular, columns: 0, rows: 0, spans: [:], canvas: wide)
        #expect(six.columns == 3)
        #expect(six.rows == 2)
    }

    @Test("手动行列 + 跨 2 列：放不下的组件进入 overflow，而不是被静默挤掉")
    func manualGridWithSpanAndOverflow() {
        let grid = GridLayoutEngine.resolve(widgets: [.cpu, .gpu, .memory, .network],
                                            layout: .compact, columns: 3, rows: 1, spans: [.gpu: 2], canvas: strip)
        #expect(grid.columns == 3)
        #expect(grid.rows == 1)
        #expect(grid.placements.map(\.widget) == [.cpu, .gpu])
        #expect(grid.placements[1].span == 2)
        #expect(grid.placements[1].column == 1)
        #expect(grid.overflow == [.memory, .network])
    }

    @Test("列太多时自动换行，并把信息密度降级而不是缩小字号")
    func stripWrapsWhenTooNarrow() {
        let widgets: [WidgetID] = [.clock, .cpu, .memory, .network, .disk, .gpu, .battery, .thermalPower]
        let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .compact, columns: 0, rows: 0, spans: [:],
                                            canvas: CGSize(width: 960, height: 480))
        #expect(grid.columns == 5)      // floor(960 / 190)
        #expect(grid.rows == 2)
        #expect(grid.density == .compact)
    }

    @Test("单元格基准按行数等分；宽屏 2 行以内保持 v0.1.2 既有比例")
    func cellUnitScalesWithRows() {
        let one = GridLayoutEngine.resolve(widgets: [.clock, .cpu], layout: .compact, columns: 0, rows: 0, spans: [:], canvas: strip)
        let two = GridLayoutEngine.resolve(widgets: [.clock, .cpu], layout: .compact, columns: 1, rows: 2, spans: [:], canvas: strip)
        #expect(abs(one.cellUnit(canvas: strip, scale: 1) - 20) < 0.001)
        #expect(abs(two.cellUnit(canvas: strip, scale: 1) - 10) < 0.001)

        let wideTwo = GridLayoutEngine.resolve(widgets: DisplayProfile.defaultWidgets(for: .regular), layout: .regular,
                                               columns: 0, rows: 0, spans: [:], canvas: wide)
        #expect(abs(wideTwo.cellUnit(canvas: wide, scale: 1) - wide.height / 40) < 0.001)
    }

    @Test("列宽变窄时按列宽等比收缩排版基准，默认宽度不受影响")
    func cellUnitShrinksWithNarrowColumns() {
        let narrow = GridLayoutEngine.resolve(widgets: [.clock, .cpu, .memory, .network, .disk], layout: .compact,
                                              columns: 0, rows: 0, spans: [:], canvas: CGSize(width: 960, height: 480))
        #expect(narrow.columns == 5)
        // 960 / 5 = 192 px 宽的格子：20 × 192 / 340
        #expect(abs(narrow.cellUnit(canvas: CGSize(width: 960, height: 480), scale: 1) - 20 * 192 / 340) < 0.001)

        // 1920 宽 5 列与 1728 宽 4 列是既有排版的调校宽度，系数为 1
        let full = GridLayoutEngine.resolve(widgets: [.clock, .cpu, .memory, .network, .disk], layout: .compact,
                                            columns: 0, rows: 0, spans: [:], canvas: CGSize(width: 1920, height: 480))
        #expect(full.cellUnit(canvas: CGSize(width: 1920, height: 480), scale: 1) == 20)
    }
}

@Suite("自定义画布")
struct CustomCanvasTests {
    @Test("自定义画布按画布自身宽高比判断紧凑 / 常规")
    func customCanvasResolvesLayoutByCanvasSize() {
        var profile = DisplayProfile()
        profile.canvas.mode = .custom
        profile.canvas.width = 1920
        profile.canvas.height = 480
        #expect(profile.resolveLayout(for: CGSize(width: 1920, height: 480)) == .compact)
        profile.canvas.width = 960
        #expect(profile.resolveLayout(for: CGSize(width: 960, height: 480)) == .compact)   // 高度 < 600 仍按紧凑
        #expect(profile.resolveLayout(for: CGSize(width: 960, height: 960)) == .regular)
    }

    @Test("画布矩形按九宫格锚点定位，越界偏移夹回屏幕内")
    func canvasFrameIsAnchoredAndClampedToScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        var canvas = CanvasConfig()
        canvas.mode = .custom
        canvas.width = 800
        canvas.height = 200

        canvas.anchor = .bottom
        #expect(DashboardWindow.resolveFrame(screenFrame: screen, canvas: canvas) == NSRect(x: 560, y: 0, width: 800, height: 200))

        canvas.anchor = .topRight
        canvas.offsetX = 500
        #expect(DashboardWindow.resolveFrame(screenFrame: screen, canvas: canvas) == NSRect(x: 1120, y: 880, width: 800, height: 200))

        canvas.mode = .fullScreen
        #expect(DashboardWindow.resolveFrame(screenFrame: screen, canvas: canvas) == screen)
    }

    @Test("「锚点 + 偏移」求出的矩形被拖动后再反解，得到同一矩形")
    func canvasCaptureRoundTripsThroughResolve() {
        let screen = NSRect(x: 100, y: -480, width: 1920, height: 1080)
        var canvas = CanvasConfig()
        canvas.mode = .custom
        canvas.width = 1200
        canvas.height = 300
        canvas.anchor = .bottomRight
        canvas.offsetX = -24
        canvas.offsetY = -40
        let frame = DashboardWindow.resolveFrame(screenFrame: screen, canvas: canvas)
        let captured = CanvasConfig.capture(windowFrame: frame, screenFrame: screen, previous: canvas)
        #expect(captured.anchor == .bottomRight)
        #expect(captured.width == 1200)
        #expect(captured.height == 300)
        #expect(captured.offsetX == -24)
        #expect(captured.offsetY == -40)
        #expect(DashboardWindow.resolveFrame(screenFrame: screen, canvas: captured) == frame)
    }
}

@Suite("采集数据模型")
struct MetricModelTests {
    @Test("SMC 各类型字节解码")
    func smcValueDecoding() {
        #expect(SMCValue(type: "ui8 ", bytes: [1]).number == 1)
        #expect(SMCValue(type: "ui32", bytes: [0x00, 0x00, 0x01, 0x69]).number == 361)      // 大端
        #expect(SMCValue(type: "si8 ", bytes: [0xFE]).number == -2)
        #expect(SMCValue(type: "fpe2", bytes: [0x0E, 0xA4]).number == 937)                  // 大端 / 4
        // PSTR = 2.83 W 的小端 float32（本机实测字节 56 4C 35 40）
        let power = SMCValue(type: "flt ", bytes: [0x56, 0x4C, 0x35, 0x40]).number
        #expect(power != nil && abs(power! - 2.833) < 0.001)
        // 旧式变长浮点：首字节 4 表示 float32
        let legacy = SMCValue(type: "fp1f", bytes: [4, 0x56, 0x4C, 0x35, 0x40]).number
        #expect(legacy != nil && abs(legacy! - 2.833) < 0.001)
        #expect(SMCValue(type: "hex_", bytes: [1, 2, 3]).number == nil)
        #expect(SMCValue(type: "flt ", bytes: [0x56]).number == nil)
    }

    @Test("FourCC 与内核期望的字节序一致")
    func fourCCMatchesKernelByteOrder() {
        // "FNum" 以大端码值写入内存后，小端字节序正好是内核期望的 m u n F
        #expect(AppleSMCClient.fourCC("FNum") == 0x464E756D)
        #expect(AppleSMCClient.fourCC("F0Ac") == 0x46304163)
        #expect(AppleSMCClient.fourCC("F0") == nil)
    }

    @Test("功耗历史按「最近 30 秒、每格 1 秒」重采样")
    func powerHistoryBins() {
        var history = PowerHistory()
        #expect(history.bins(now: 100).count == 30)
        #expect(history.bins(now: 100).reduce(0, +) == 0)

        // 每 2 秒一个采样：10、12、14
        history.push(time: 94, watts: 10)
        history.push(time: 96, watts: 12)
        history.push(time: 98, watts: 14)
        let bins = history.bins(now: 100)
        #expect(bins.count == 30)
        #expect(bins[0] == 0)          // 70–71 s，早于首个采样
        #expect(bins[24] == 10)        // 94–95 s 起沿用首个采样
        #expect(bins[26] == 12)
        #expect(bins[28] == 14)
        #expect(bins[29] == 14)        // 最新一格沿用最后一个已知值
    }

    @Test("功耗历史只保留有限个采样")
    func powerHistoryKeepsBoundedSamples() {
        var history = PowerHistory()
        for i in 0..<200 {
            history.push(time: Double(i), watts: Double(i))
        }
        #expect(history.samples.count <= 40)
    }

    @Test("温度分区按传感器家族聚合，排除校准值，按温度降序取前 5 路")
    func thermalChannelsGroupByFamily() {
        let sensors = [
            ThermalSensorReading(name: "PMU tdie1", celsius: 42.3),
            ThermalSensorReading(name: "PMU tdie2", celsius: 40.7),
            ThermalSensorReading(name: "PMU2 tdie3", celsius: 37.2),
            ThermalSensorReading(name: "NAND CH0 temp", celsius: 39.0),
            ThermalSensorReading(name: "PMU tcal", celsius: 51.8),
        ]
        let channels = ThermalProvider.channels(from: sensors)
        #expect(channels.map(\.id) == ["PMU-D", "NAND-T", "PMU2-D"])
        #expect(abs(channels[0].celsius - 41.5) < 0.001)

        #expect(ThermalProvider.isSoCSensor("PMU2 tdie10"))
        #expect(ThermalProvider.isSoCSensor("SOC MTR Temp Sensor"))
        #expect(ThermalProvider.isSoCSensor("PMU tdev1") == false)
        #expect(ThermalProvider.channelLabel(family: "PMU tdev") == "PMU-V")
    }

    @Test("分区名：三个集群键都对得上时是 CPU-P / CPU-E / GPU 加 PMU、SSD，每个集群取最高的一路")
    func thermalZonesNamed() {
        let keys = ThermalZones.clusterKeys(from: ["FNum", "Tp05", "Te07", "Tg01", "TH0a", "Tp0A", "Battery", "THSP", "Tp09"])
        #expect(keys["Tp"] == ["Tp05", "Tp0A", "Tp09"])
        #expect(keys["Te"] == ["Te07"])
        #expect(keys["Tg"] == ["Tg01"])
        #expect(keys["TH0"] == ["TH0a"])
        #expect(ThermalZones.hasAllClusters(keys))
        // 性能核里 5 °C 是占位值，取最高的 42.5
        let values = ["Tp05": 41.0, "Tp0A": 5.0, "Tp09": 42.5, "Te07": 40.5, "Tg01": 39.8, "TH0a": 39.3]
        let named = ThermalZones.channels(clusterKeys: keys, values: values, pmuCelsius: 58, ssdCelsius: nil)
        #expect(named?.map(\.id) == ["CPU-P", "CPU-E", "GPU", "PMU", "SSD"])
        #expect(named?.map(\.celsius) == [42.5, 40.5, 39.8, 58, 39.3])
        // NAND 的读数优先于 SMC 的 TH0*
        let withNand = ThermalZones.channels(clusterKeys: keys, values: values, pmuCelsius: 58, ssdCelsius: 44)
        #expect(withNand?.last?.id == "SSD")
        #expect(withNand?.last?.celsius == 44)
        // 没有 PMU 也没有 SSD 时只剩三个集群
        #expect(ThermalZones.channels(clusterKeys: keys, values: values, pmuCelsius: nil, ssdCelsius: nil)?.count == 4)
    }

    @Test("分区名：任何一个集群对不上就回退，不编造对应关系")
    func thermalZonesFallBack() {
        let keys = ThermalZones.clusterKeys(from: ["Tp05", "Te07", "TH0a"])
        #expect(!ThermalZones.hasAllClusters(keys))
        let values = ["Tp05": 41.0, "Te07": 40.5, "TH0a": 39.3]
        #expect(ThermalZones.channels(clusterKeys: keys, values: values, pmuCelsius: 58, ssdCelsius: 44) == nil)
        // 键在但读数无效（0 或超出范围）
        let all = ThermalZones.clusterKeys(from: ["Tp05", "Te07", "Tg01"])
        #expect(ThermalZones.channels(clusterKeys: all, values: ["Tp05": 41, "Te07": 40, "Tg01": 0], pmuCelsius: nil, ssdCelsius: nil) == nil)
        #expect(ThermalZones.channels(clusterKeys: all, values: ["Tp05": 41, "Te07": 40, "Tg01": 400], pmuCelsius: nil, ssdCelsius: nil) == nil)
        #expect(ThermalZones.channels(clusterKeys: [:], values: values, pmuCelsius: nil, ssdCelsius: nil) == nil)
    }
}

@Suite("调试覆盖与样例数据")
struct LaunchOverridesTests {
    @Test("环境变量解析：去重、丢弃未知、收进合法范围")
    func launchOverridesParsing() throws {
        let overrides = LaunchOverrides(environment: [
            "BARDESK_WIDGETS": "clock, gpu,cpu,gpu,holo",
            "BARDESK_PRESET": "dev6",
            "BARDESK_GRID_COLS": "99",
            "BARDESK_CANVAS": "960x540@bottomRight+10-20",
            "BARDESK_BATTERY": "0",
        ])
        #expect(overrides.widgets == [.clock, .gpu, .cpu])
        #expect(overrides.preset == .dev6)
        #expect(overrides.columns == 12)
        #expect(overrides.hasBattery == false)
        let canvas = try #require(overrides.canvas)
        #expect(canvas.mode == .custom)
        #expect(canvas.width == 960)
        #expect(canvas.anchor == .bottomRight)
        #expect(canvas.offsetX == 10)
        #expect(canvas.offsetY == -20)

        // 预设先应用，显式组件列表随后覆盖
        var profile = DisplayProfile()
        profile = profile.applying(LaunchOverrides(environment: ["BARDESK_PRESET": "classic5", "BARDESK_WIDGETS": "clock,cpu"]))
        #expect(profile.enabledWidgets == [.clock, .cpu])
        #expect(profile.customLayout)
        #expect(profile.preset == nil)

        // 默认不覆盖任何字段
        let none = LaunchOverrides(environment: [:])
        #expect(none.widgets == nil)
        #expect(none.canvas == nil)
        #expect(none.previewData == false)
    }

    @Test("样例快照随电池能力变化")
    func previewSnapshotReflectsBatteryCapability() {
        let laptop = PreviewData.snapshot(hasBattery: true)
        #expect(laptop.battery.hasBattery)
        #expect(laptop.battery.isCharging)
        #expect(laptop.battery.percent == 84)

        let desktop = PreviewData.snapshot(hasBattery: false)
        #expect(desktop.battery.hasBattery == false)
        #expect(desktop.battery.isOnAC)
        #expect(desktop.power.history.count == 30)
        #expect(desktop.thermal.channels.count == 5)
    }
}

// edit 1796826962
