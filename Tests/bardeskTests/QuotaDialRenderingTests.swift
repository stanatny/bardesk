import AppKit
import SwiftUI
import Testing
@testable import bardesk

@Suite("刻度台额度表盘")
@MainActor
struct QuotaDialRenderingTests {
    @Test("3×3 布局单格及双格的每个来源都保留表盘", arguments: [1, 2], [258, 184])
    func wideCells(span: Int, height: Int) throws {
        let context = try #require(QuotaPreview.context(environment: [
            "BARDESK_PREVIEW_DATA": "1", "BARDESK_DEFAULTS_SUITE": "test.dials",
            "BARDESK_QUOTA_SOURCES": "codex,claude,zhipu,kimi,deepseek,moonshot,openrouter",
            "BARDESK_QUOTA_PREVIEW": "zhipu"
        ]))
        let spread = try #require(QuotaPreview.spread(context: context, span: span))
        // 1728×1117 画布，时钟占顶栏，下面三行每格 546×258。另测压矮后的小盘。
        let tile = QuotaTile(page: spread.first, span: span, unit: 18.62, regular: true,
                             matrix: false, companion: spread.second)
            .frame(width: CGFloat(span * 546), height: CGFloat(height))
        let image = try #require(ImageRenderer(content: tile).cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        for column in 0..<span {
            #expect(hasDialFace(bitmap, offset: column * 546), "来源列 \(column + 1) 缺少表盘")
        }
    }

    // 每列宽度、格高、排版单位、常规布局、上排同格圆表的参考外径。
    @Test("双格积分与月度代码明细不挤小表盘，两盘分别对齐所在列", arguments: [
        (815, 333, 24.0, true, 140),
        (400, 333, 24.0, true, 140),
        (546, 258, 18.62, true, 102),
        // 六列长条屏按单列可用宽度计算，和同排 GPU 一致，外径约 221 点。
        (311, 430, 18.8, false, 221)
    ])
    func creditsAndMonthlyCode(columnWidth: Int, height: Int, unit: Double, regular: Bool, reference: Int) throws {
        let context = try #require(QuotaPreview.context(environment: [
            "BARDESK_PREVIEW_DATA": "1", "BARDESK_DEFAULTS_SUITE": "test.dials",
            "BARDESK_QUOTA_SOURCES": "codex,kimi", "BARDESK_QUOTA_PREVIEW": "codex",
            "BARDESK_QUOTA_STATE": "creditsWeek"
        ]))
        let spread = try #require(QuotaPreview.spread(context: context, span: 2))
        let tile = QuotaTile(page: spread.first, span: 2, unit: unit, regular: regular,
                             matrix: false, companion: spread.second)
            .frame(width: CGFloat(columnWidth * 2), height: CGFloat(height))
        let bitmap = NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: tile).cgImage))
        let left = try #require(faceRange(bitmap, columns: 0..<columnWidth))
        let right = try #require(faceRange(bitmap, columns: columnWidth..<(2 * columnWidth)))
        #expect(abs(left.count - right.count) <= 4)
        for (column, face) in [left, right].enumerated() {
            let center = face.lowerBound + face.count / 2
            let expected = column * columnWidth + columnWidth / 2
            #expect(abs(center - expected) <= 3, "第 \(column + 1) 列盘心 \(center)，列中心 \(expected)")
            #expect(abs(face.count - reference) <= 12, "第 \(column + 1) 列实际盘宽 \(face.count)")
        }
    }

    // 在透明背景上找盘面横截线。取第 5 宽的一行，排除偶然连成一片的文字、表针和外圈刻度。
    private func faceRange(_ bitmap: NSBitmapImageRep, columns: Range<Int>) -> Range<Int>? {
        var rows: [Range<Int>] = []
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
            var start = columns.lowerBound
            var widest = start..<start
            for x in stride(from: columns.lowerBound, to: columns.upperBound, by: 2) {
                if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                    if x + 2 - start > widest.count { widest = start..<(x + 2) }
                } else {
                    start = x + 2
                }
            }
            if widest.count >= 64 { rows.append(widest) }
        }
        return rows.sorted { $0.count > $1.count }.dropFirst(4).first
    }

    // 透明背景上采样连续的表盘底色，排除仅有文字的情况，不依赖字体、时间或精确颜色。
    private func hasDialFace(_ bitmap: NSBitmapImageRep, offset: Int) -> Bool {
        var filledRows = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 8) {
            var run = 0
            for x in stride(from: offset, to: offset + 546, by: 8) {
                run = (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 ? run + 1 : 0
                if run >= 9 { break }
            }
            filledRows = run >= 9 ? filledRows + 1 : 0
            if filledRows >= 9 { return true }
        }
        return false
    }
}
