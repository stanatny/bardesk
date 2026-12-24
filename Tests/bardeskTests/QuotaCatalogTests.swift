import Foundation
import Testing
@testable import bardesk

@Suite("额度来源与官网入口")
struct QuotaCatalogTests {
    let now = Date(timeIntervalSince1970: 1_767_311_999)

    @Test("按品牌、别名、站点和多关键字筛选，官网入口与可连接来源分离")
    func catalog() throws {
        let all = QuotaSource.allCases
        #expect(all.filter { $0.matches(" KIMI ") } == [.kimi, .moonshot, .moonshotGlobal])
        #expect(all.filter { $0.matches("GLM 国际") } == [.zai])
        #expect(all.filter { $0.matches("copilot") } == [.copilot])
        #expect(all.filter { $0.matches("豆包 agent") } == [.arkAgent])
        #expect(all.filter { $0.matches("混元") } == [.tencentHY])
        #expect(all.filter { $0.matches("小米 积分") } == [.mimoPlan])
        #expect(all.filter { $0.matches("TraeX Agent Plan") } == [.traeX])
        #expect(all.filter { $0.matches("TraeX 积分") }.isEmpty)
        #expect(QuotaSource.traeX.title == "TraeX" && QuotaSource.traeX.subtitle == "Agent Plan")
        #expect(all.filter { $0.matches("openai API") }.isEmpty)
        #expect(QuotaWebsite.all.filter { $0.matches("openai API") }.map(\.name) == ["OpenAI API"])
        #expect(QuotaWebsite.all.allSatisfy { $0.url.scheme == "https" && $0.url.host != nil })
        for zh in [false, true] {
            #expect(Set(all.map { $0.displayName(zh) }).count == all.count)
        }
        for source in all {
            #expect(source.needsKey == (source.command == nil && source != .claude))
            #expect(source.setupURL.scheme == "https")
        }
    }

    @Test("所有来源独立授权，保留顺序和周期，官网链接不参与查询")
    func sources() async throws {
        var prefs = QuotaPreferences(sources: QuotaSource.allCases)
        prefs.connections = [.arkCoding: .direct, .tencentHY: .direct, .moonshot: .direct]
        prefs.periods = [.arkCoding: .monthly, .arkAgent: .week]
        let stored = try JSONEncoder().encode(prefs)
        #expect(try JSONDecoder().decode(QuotaPreferences.self, from: stored) == prefs)
        let batch = await QuotaRouter.fetch(prefs) { group in
            let source = try #require(group.first)
            #expect(group.count == 1)
            return [source: .init(source: source, fetchedAt: Date())]
        }
        #expect(Set(batch.readings.keys) == Set(prefs.connections.keys))
        #expect(batch.issues.count + batch.readings.count == prefs.sources.count)
        #expect(batch.issues.values.allSatisfy { $0 == .unconfigured })
        let quotas = QuotaReading(source: .arkCoding, fetchedAt: now, session: .init(percent: 34),
                                  week: .init(percent: 66), monthTotal: .init(percent: 88))
        let page = QuotaPage.make(preferences: prefs, index: try #require(prefs.sources.firstIndex(of: .arkCoding)),
                                  readings: [.arkCoding: quotas], now: now)
        #expect(page.reading?.session == nil && page.reading?.week == nil)
        #expect(page.reading?.monthTotal?.percent == 88)
    }

    @Test("MiMo 周期按 UTC 解析，不假定是月包，余额扣除冻结部分")
    func mimo() throws {
        let json = """
        {"object":"token_plan","period":{"end_at":"2027-09-21 23:59:59"},
         "quota":{"total_credits":10000000,"used_credits":1500000,"remaining_credits":8500000}}
        """
        let plan = try QuotaAPI.decode(Data(json.utf8), source: .mimoPlan, now: now)
        let end = try #require(QuotaCLI.date("2027-09-21T23:59:59Z"))
        #expect(plan.cycle == QuotaWindow(percent: 85, reset: end))
        #expect(plan.remaining == 8_500_000 && plan.limit == 10_000_000)
        #expect(plan.monthTotal == nil && plan.money == nil)
        let wallet = Data("""
        {"object":"balance","balance_infos":[{"currency":"CNY","total_available":"500.50","frozen_balance":"33.25"}],"is_available":true}
        """.utf8)
        let balance = try QuotaAPI.decode(wallet, source: .mimo, now: now)
        #expect(balance.money == QuotaMoney(currency: "CNY", total: 467.25, available: true))
        for bad in [json.replacingOccurrences(of: "2027-09-21", with: "2027-02-29"),
                    json.replacingOccurrences(of: "8500000", with: "10000001")] {
            #expect(throws: QuotaIssue.invalidResponse) {
                try QuotaAPI.decode(Data(bad.utf8), source: .mimoPlan, now: now)
            }
        }
        #expect(throws: QuotaIssue.invalidResponse) { try QuotaAPI.decode(wallet, source: .mimoPlan, now: now) }
    }

    @Test("OpenRouter 限额不代表账户余额，不能沿用工作区重置时间或无限额的旧读数")
    func budget() throws {
        let json = """
        {"data":{"limit":200,"limit_remaining":25.23,"budgets":[
          {"scope":"workspace","resets_at":"2027-04-01T00:00:00Z"},
          {"scope":"key_limit","resets_at":"2027-01-01T00:00:00.000Z"}]}}
        """
        let value = try QuotaAPI.decode(Data(json.utf8), source: .openrouterBudget, now: now)
        #expect(value.money?.total == 25.23)
        #expect(value.money?.reset == QuotaCLI.date("2027-01-01T00:00:00Z"))
        #expect(throws: QuotaIssue.noBudget) {
            try QuotaAPI.decode(Data(#"{"data":{"limit":null,"limit_remaining":null}}"#.utf8),
                                source: .openrouterBudget, now: now)
        }
        #expect(!QuotaIssue.noBudget.keepLastReading && !QuotaIssue.noQuota.keepLastReading)
    }

    @Test("Z.ai 按国际站返回的窗口解析，不混入工具查询额度")
    func zai() throws {
        let data = Data("""
        {"code":200,"success":true,"data":{"limits":[
         {"type":"TIME_LIMIT","unit":5,"number":1,"percentage":90},
         {"type":"TOKENS_LIMIT","unit":6,"percentage":30},
         {"type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":82.5}]}}
        """.utf8)
        let value = try QuotaAPI.decode(data, source: .zai, now: now)
        #expect(value.source == .zai && value.session?.percent == 17.5 && value.week?.percent == 70)
        #expect(value.monthTotal == nil)
    }

    @Test("套餐和密钥到期后，即使刚刚拉取也要标记读数过期")
    func stale() {
        for item in [QuotaReading(source: .openrouterBudget, fetchedAt: now, money: .init(currency: "USD", total: 2, reset: now)),
                     QuotaReading(source: .mimoPlan, fetchedAt: now, cycle: .init(percent: 10, reset: now))] {
            let page = QuotaPage.make(preferences: .init(sources: [item.source]), index: 0, readings: [item.source: item], now: now)
            #expect(page.failed)
        }
    }
}
