import Foundation
import Testing
@testable import bardesk

@Suite("竖屏排版回归")
struct PortraitLayoutTests {
    @Test("超宽大屏沿用长条布局，字号兼顾列宽与行高")
    func ultraWideStripCapsAtCellWidth() {
        for size in [CGSize(width: 3440, height: 1440), CGSize(width: 5120, height: 2160)] {
            #expect(DisplayProfile.autoLayout(for: size) == .compact)
            for cols in [5, 7, 8] {
                let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .compact,
                                                    columns: cols, rows: 0, spans: [:], canvas: size)
                let unit = grid.cellUnit(canvas: size, scale: 1.5)
                #expect(unit <= size.width / CGFloat(cols) / 16)
                #expect(unit <= size.height / CGFloat(grid.rows) / 19)
            }
        }
    }

    private let widgets = DisplayProfile.defaultWidgets(for: .regular)

    @Test("竖屏自动网格用两列四行，全部组件可见")
    func portraitGridUsesAvailableHeight() {
        for size in [CGSize(width: 1080, height: 1920), CGSize(width: 1437, height: 2554)] {
            let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .regular,
                                                columns: 0, rows: 0, spans: [:], canvas: size)
            #expect(grid.columns == 2)
            #expect(grid.rows == 4)
            #expect(grid.placements.count == 7 && grid.overflow.isEmpty)
        }
    }

    @Test("手动四列保留布局，缩放后的内容仍受单元格宽度约束")
    func portraitManualGridDoesNotOverflowHorizontally() {
        let size = CGSize(width: 1437, height: 2554)
        for scale in [0.75, 1, 1.5, 2] {
            let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .regular,
                                                columns: 4, rows: 2, spans: [:], canvas: size)
            #expect(grid.columns == 4 && grid.rows == 2)
            #expect(grid.cellUnit(canvas: size, scale: scale) <= size.width / 4 / 14)
        }
    }

    @Test("竖屏手动行列与跨列不被自动适配覆盖")
    func explicitGridAndSpansArePreserved() {
        let size = CGSize(width: 1080, height: 1920)
        let grid = GridLayoutEngine.resolve(widgets: [.cpu, .memory, .network, .disk], layout: .regular,
                                            columns: 3, rows: 2, spans: [.memory: 2], canvas: size)
        #expect(grid.columns == 3 && grid.rows == 2)
        #expect(grid.placements.first { $0.widget == .memory }?.span == 2)
        #expect(grid.placements.first { $0.widget == .network }?.row == 1)
        #expect(grid.overflow.isEmpty)
    }

    @Test("页首按可用宽度封顶，常见横屏与长条屏保留原有比例")
    func headerFitsPortraitWithoutChangingLandscape() {
        for size in [CGSize(width: 600, height: 1066), CGSize(width: 1080, height: 1920),
                     CGSize(width: 1437, height: 2554)] {
            let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .regular,
                                                columns: 0, rows: 0, spans: [:], canvas: size)
            #expect(grid.heroUnit(canvas: size, scale: 2) <= size.width / 60)
        }
        let wide = CGSize(width: 1728, height: 1117)
        let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .regular,
                                            columns: 0, rows: 0, spans: [:], canvas: wide)
        #expect(grid.heroUnit(canvas: wide, scale: 1) == wide.height / 40)
        let strip = CGSize(width: 1920, height: 480)
        let compact = GridLayoutEngine.resolve(widgets: widgets, layout: .compact,
                                               columns: 0, rows: 0, spans: [:], canvas: strip)
        #expect(compact.heroUnit(canvas: strip, scale: 1) == 20)
    }

    @Test("很窄的竖屏自动改用单列，已有固定网格不受影响")
    func narrowPortraitCanUseOneColumn() {
        let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .regular,
                                            columns: 0, rows: 0, spans: [:], canvas: CGSize(width: 360, height: 800))
        #expect(grid.columns == 1 && grid.rows == 7)
        #expect(grid.overflow.isEmpty)
    }

    @Test("放大缩放时仍为每行标题、图表、读数和注释保留高度")
    func portraitScaleKeepsRowHeight() {
        let size = CGSize(width: 1437, height: 2554)
        let grid = GridLayoutEngine.resolve(widgets: widgets, layout: .regular,
                                            columns: 0, rows: 0, spans: [:], canvas: size)
        #expect(grid.cellUnit(canvas: size, scale: 2) <= size.height / CGFloat(grid.rows) / 18)
    }
}
