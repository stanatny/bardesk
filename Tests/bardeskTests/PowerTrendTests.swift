import Foundation
import SwiftUI
import Testing
@testable import bardesk

@Suite("圆表与矩阵的整机功耗走势")
struct PowerTrendTests {
    @Test("启动前留白，唯一的当前值落在最右侧")
    func startup() {
        let trend = PowerTrend(history: Array(repeating: 0, count: 30), watts: 20.8)
        #expect(trend.values == [20.8])
        #expect(trend.firstIndex == 29)
        #expect(trend.ceiling == 30)
        #expect(PowerTrend(history: [], watts: 0).values == [0])
    }

    @Test("只显示最近 30 秒，读数自左向右，功耗越大位置越高")
    func leftToRight() {
        let history = [900.0] + (1...30).map { Double($0) }
        let trend = PowerTrend(history: history, watts: 30)
        #expect(trend.values.count == 30)
        #expect(trend.firstIndex == 0)
        #expect(trend.ceiling == 30)
        let path = PowerHistorySparkline(trend: trend).path(in: CGRect(x: 0, y: 0, width: 87, height: 30))
        #expect(path.currentPoint == CGPoint(x: 87, y: 0))
        #expect(path.boundingRect == CGRect(x: 0, y: 0, width: 87, height: 29))
    }

    @Test("缺失时不延长旧读数，断点前的无效历史不画，测得的零值保留")
    func missingData() {
        #expect(PowerTrend(history: [22, 22], watts: nil).values.isEmpty)
        #expect(PowerTrend(history: [22, 22], watts: .nan).values.isEmpty)
        let trend = PowerTrend(history: [91, .infinity, 12, 0, 23], watts: 23)
        #expect(trend.values == [12, 0, 23])
        #expect(trend.firstIndex == 27)
    }
}
