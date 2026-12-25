import SwiftUI

/// 一个组件在网格中的落位
struct WidgetPlacement: Equatable, Identifiable {
    let widget: WidgetID
    let column: Int
    let row: Int
    let span: Int

    /// 每个组件在一屏里只出现一次，直接用组件 ID 标识
    var id: String { widget.rawValue }
}

/// 单元格信息密度：列太窄时隐藏次要文案，而不是把字号缩到下限以下
enum GridDensity: Equatable {
    case full      // 单元宽 ≥ 250 px：完整标题与文案
    case compact   // 175–250 px：短标题
    case minimal   // < 175 px：只保留主读数

    /// 顶栏标签里的叫法（设计板 03：「4×2 · 全量点亮」）
    var titleKey: L10nKey {
        switch self {
        case .full: return .densityFull
        case .compact: return .densityCompact
        case .minimal: return .densityMinimal
        }
    }
}

/// 一次解析出的网格：列数、行数、页首时钟与各组件落位
struct GridLayout: Equatable {
    let columns: Int
    let rows: Int
    /// 宽屏布局把时钟放到页首（整行），不占网格
    let heroClock: Bool
    /// 行优先的组件落位
    let placements: [WidgetPlacement]
    /// 固定行数下放不下的组件（不显示）
    let overflow: [WidgetID]
    let density: GridDensity
    let isRegular: Bool

    /// 单元格排版基准：以画布高度为基准按行数等分。
    /// 宽屏 2 行以内保持 v0.1.2 的既有比例，3 行以上才按行数收缩；
    /// 列宽窄于既有排版宽度时再按列宽等比收缩，避免内容横向溢出。
    func cellUnit(canvas: CGSize, scale: Double) -> CGFloat {
        let canvasUnit = canvas.height / (isRegular ? 40.0 : 24.0)
        let rowFactor = isRegular ? min(1.0, 2.0 / Double(max(rows, 1))) : 1.0 / Double(max(rows, 1))
        let heightUnit = canvasUnit * CGFloat(rowFactor) * CGFloat(scale) * widthFit(canvas: canvas)
        // 21:9 的大屏也走长条布局。只按高度放大会让英文读数跨到下一列；
        // 每列至少容纳 16 个排版单位，放大后也给上下相邻行留下间隙。
        if !isRegular {
            return min(heightUnit, canvas.width / CGFloat(max(columns, 1)) / 16,
                       canvas.height / CGFloat(max(rows, 1)) / 19)
        }
        // 竖屏不能仅随高度放大；缩放之后仍须为同一格内的读数和图表保留横向空间。
        let widthUnit = canvas.width / CGFloat(max(columns, 1)) / 14
        // 每一行还要容纳标题、舞台、读数、注释与留白；放大设置不能挤入相邻行。
        let rowUnit = canvas.height / CGFloat(max(rows, 1)) / 18
        return min(heightUnit, widthUnit, rowUnit)
    }

    /// 页首不随网格行数缩放，但也必须受整个画布宽度约束。
    func heroUnit(canvas: CGSize, scale: Double) -> CGFloat {
        let heightUnit = canvas.height / (isRegular ? 40 : 24) * CGFloat(scale)
        return isRegular ? min(heightUnit, canvas.width / 60) : heightUnit
    }

    /// 列宽自适应系数：v0.1.2 的排版按 5 列 / 4 列的宽度调校，列更窄时等比收缩（最小 0.5），
    /// 字号自身的 14 px 下限由各皮肤保证。
    func widthFit(canvas: CGSize) -> CGFloat {
        let cellWidth = canvas.width / CGFloat(max(columns, 1))
        let reference: CGFloat = isRegular ? 380 : 340
        return max(0.5, min(1, cellWidth / reference))
    }

    /// 实际占用的行数（没有任何组件时为 0）
    var usedRows: Int { placements.isEmpty ? 0 : rows }
}

/// 自由网格引擎：自动行列计算 + 手动行列锁定 + 跨格排布 + 字号下限保护
enum GridLayoutEngine {
    /// 窄副屏单列的最小可读宽度（低于它就换行）
    static let minCellWidth: CGFloat = 190
    /// 窄副屏单行最多 8 列
    static let maxStripColumns = 8

    /// 解析网格。columns / rows 为 0 表示自动。
    static func resolve(widgets: [WidgetID], layout: LayoutMode, columns manualColumns: Int, rows manualRows: Int,
                        spans: [WidgetID: Int], canvas: CGSize) -> GridLayout {
        let regular = layout == .regular
        // 宽屏把时钟放到页首（整行），其余组件进入网格
        let heroClock = regular && widgets.contains(.clock)
        let tiles = heroClock ? widgets.filter { $0 != .clock } : widgets

        // 自动网格按占用列数选择宽度；包含用户显式跨列，不仅按组件数量推算。
        let requestedSlots = tiles.reduce(0) { $0 + max(1, spans[$1] ?? WidgetRegistry.descriptor($1).defaultSpan) }
        let columns = max(1, min(manualColumns > 0 ? manualColumns : autoColumns(for: requestedSlots, regular: regular, canvasWidth: canvas.width, canvasHeight: canvas.height), 12))

        // 行优先排布；固定行数时放不下的组件进入 overflow
        var placements: [WidgetPlacement] = []
        var overflow: [WidgetID] = []
        let rowCap = manualRows > 0 ? manualRows : Int.max
        var row = 0
        var column = 0
        for widget in tiles {
            let span = max(1, min(spans[widget] ?? WidgetRegistry.descriptor(widget).defaultSpan, columns))
            if column + span > columns {
                row += 1
                column = 0
            }
            if row >= rowCap {
                overflow.append(widget)
                continue
            }
            placements.append(WidgetPlacement(widget: widget, column: column, row: row, span: span))
            column += span
            if column >= columns {
                row += 1
                column = 0
            }
        }
        let rows = manualRows > 0 ? manualRows : max(1, (placements.last?.row ?? -1) + 1)

        let cellWidth = canvas.width / CGFloat(columns)
        let density: GridDensity = cellWidth >= 250 ? .full : (cellWidth >= 175 ? .compact : .minimal)
        return GridLayout(columns: columns, rows: rows, heroClock: heroClock, placements: placements,
                          overflow: overflow, density: density, isRegular: regular)
    }

    /// 自动列数
    static func autoColumns(for count: Int, regular: Bool, canvasWidth: CGFloat, canvasHeight: CGFloat = 0) -> Int {
        guard count > 0 else { return regular ? 1 : 1 }
        if regular {
            // 竖屏利用纵向空间；显式指定的行列与跨列已在调用方保留。
            if canvasHeight > canvasWidth {
                return min(count, max(1, min(2, Int(canvasWidth / minCellWidth))))
            }
            // 宽屏在 2–4 列里选留白最少的一档，留白相同时取更多列：
            // 8 个排 4×2，6 个排 3×3 而不是 4+2，5 个排成 3+2 而不是 4+1
            var best = 1
            var bestBlanks = Int.max
            for candidate in stride(from: 4, through: 2, by: -1) {
                let blanks = candidate * Int(ceil(Double(count) / Double(candidate))) - count
                if blanks < bestBlanks {
                    bestBlanks = blanks
                    best = candidate
                }
            }
            return min(best, count)
        }
        let fit = max(1, min(maxStripColumns, Int(canvasWidth / minCellWidth)))
        return max(1, min(count, fit))
    }
}

/// 网格排布局：按行列与跨列把子视图放进等宽等高的格子（子视图顺序与 placements 一致）
struct TileGridLayout: Layout {
    let columns: Int
    let rows: Int
    let placements: [WidgetPlacement]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard columns > 0, rows > 0 else { return }
        let cellWidth = bounds.width / CGFloat(columns)
        let cellHeight = bounds.height / CGFloat(rows)
        let debug = ProcessInfo.processInfo.environment["BARDESK_DEBUG_LAYOUT"] == "1"
        for (index, subview) in subviews.enumerated() {
            guard index < placements.count else { break }
            let placement = placements[index]
            let proposal = ProposedViewSize(width: cellWidth * CGFloat(placement.span), height: cellHeight)
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(placement.column) * cellWidth,
                            y: bounds.minY + CGFloat(placement.row) * cellHeight),
                anchor: .topLeading,
                proposal: proposal
            )
            if debug {
                let fitted = subview.sizeThatFits(proposal)
                let dimensions = subview.dimensions(in: proposal)
                NSLog("[bardesk] layout cell=%@ r=%d c=%d span=%d cell=%.1fx%.1f fitted=%.1fx%.1f dimensions=%.1fx%.1f",
                      placement.widget.rawValue, placement.row, placement.column, placement.span,
                      cellWidth, cellHeight, fitted.width, fitted.height, dimensions.width, dimensions.height)
            }
        }
        if debug {
            NSLog("[bardesk] layout bounds=%.1fx%.1f columns=%d rows=%d subviews=%d", bounds.width, bounds.height, columns, rows, subviews.count)
        }
    }
}
