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
