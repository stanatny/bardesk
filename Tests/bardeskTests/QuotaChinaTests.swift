import Foundation
import Testing
@testable import bardesk

@Suite("Kimi 开放平台余额")
struct QuotaChinaTests {
    private let now = Date(timeIntervalSince1970: 1_767_311_999)

    @Test("中国站和国际站各用独立的 API 密钥和币种，不混用 Kimi Code 的订阅")
    func sites() throws {
        let response = Data("""
            {"code":0,"status":true,"scode":"0x0","data":{
                "available_balance":49.58894,"cash_balance":3.00001,"voucher_balance":46.58893}}
            """.utf8)
        for (source, currency) in [(QuotaSource.moonshot, "CNY"), (.moonshotGlobal, "USD")] {
            let reading = try QuotaAPI.decode(response, source: source, now: now)
            #expect(source.needsKey)
            #expect(source.provider != QuotaSource.kimi.provider)
            let money = QuotaMoney(currency: currency, total: Decimal(string: "49.58894")!,
                                   paid: Decimal(string: "3.00001")!, granted: Decimal(string: "46.58893")!,
                                   available: true)
            #expect(reading == QuotaReading(source: source, fetchedAt: now, money: money))
        }
        #expect(QuotaSource.moonshot.provider != QuotaSource.moonshotGlobal.provider)
        #expect(throws: QuotaIssue.unsupported) { try QuotaChina.decode(response, source: .kimi, now: now) }
    }

    @Test("现金欠费仍可用代金券，余额为零时显示不可用，不判定为密钥错误")
    func debt() throws {
        for balance in [6, 0] {
            let response = Data("""
                {"code":0,"status":true,"data":{
                    "available_balance":\(balance),"cash_balance":-1,"voucher_balance":\(balance)}}
                """.utf8)
            let reading = try QuotaAPI.decode(response, source: .moonshot, now: now)
            #expect(reading.money == QuotaMoney(currency: "CNY", total: Decimal(balance), paid: -1,
                                                granted: Decimal(balance), available: balance > 0))
        }
    }

    @Test("拒绝业务失败、缺失读数、损坏的金额和负值代金券")
    func invalid() {
        for body in [#"{"code":1,"status":true}"#, #"{"code":0,"status":false}"#] {
            #expect(throws: QuotaIssue.unavailable) {
                try QuotaAPI.decode(Data(body.utf8), source: .moonshot, now: now)
            }
        }
        for wallet in ["null", "{}", #"{"available_balance":false,"cash_balance":0,"voucher_balance":0}"#,
                       #"{"available_balance":1,"cash_balance":2,"voucher_balance":-1}"#,
                       #"{"available_balance":"1USD","cash_balance":1,"voucher_balance":0}"#] {
            let response = Data(#"{"code":0,"status":true,"data":\#(wallet)}"#.utf8)
            #expect(throws: QuotaIssue.invalidResponse) {
                try QuotaAPI.decode(response, source: .moonshotGlobal, now: now)
            }
        }
    }
}
