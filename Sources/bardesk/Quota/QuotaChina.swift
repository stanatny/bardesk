import Foundation

/// Kimi 开放平台与 Kimi Code 独立结算。站点决定币种，不能用另一站的密钥重试。
enum QuotaChina {
    static func decode(_ data: Data, source: QuotaSource, now: Date) throws -> QuotaReading {
        let currency: String
        switch source {
        case .moonshot: currency = "CNY"
        case .moonshotGlobal: currency = "USD"
        default: throw QuotaIssue.unsupported
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let response = try? decoder.decode(Moonshot.self, from: data) else {
            throw QuotaIssue.invalidResponse
        }
        guard response.code == 0, response.status else { throw QuotaIssue.unavailable }
        guard let wallet = response.data, wallet.availableBalance.isFinite, wallet.cashBalance.isFinite,
              wallet.voucherBalance.isFinite, wallet.voucherBalance >= 0 else {
            throw QuotaIssue.invalidResponse
        }
        // 现金余额可以为负。此时服务商按代金券余额计算可用总额，不能自行相加。
        let money = QuotaMoney(currency: currency, total: wallet.availableBalance, paid: wallet.cashBalance,
                               granted: wallet.voucherBalance, available: wallet.availableBalance > 0)
        return QuotaReading(source: source, fetchedAt: now, money: money)
    }

    private struct Moonshot: Decodable {
        struct Wallet: Decodable {
            let availableBalance, cashBalance, voucherBalance: Decimal
        }
        let code: Int
        let status: Bool
        let data: Wallet?
    }
}
