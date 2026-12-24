import Foundation

extension QuotaCLI {
    /// 凭据和地域由用户的 tccli 默认配置提供。两种个人版套餐分别请求，不读取或传递密钥。
    static func tencent(_ executable: URL, source: QuotaSource) throws -> QuotaReading {
        let product = try tencentProduct(source)
        let process = try QuotaCLIProcess(executable, arguments: [
            "tokenhub", "DescribeTokenPlanPersonalPackage", "--ProductType", product,
            "--version", "2026-03-22", "--endpoint", "tokenhub.tencentcloudapi.com",
            "--output", "json", "--timeout", "15",
            "--filter", "{ProductType:ProductType,PackageStatus:PackageStatus,TotalCredits:TotalCredits,TotalUsed:TotalUsed}"
        ])
        defer { process.stop() }
        let result = try process.finish()
        guard result.status == 0 else { throw QuotaIssue.cliConfig }
        return try decodeTencent(json(result.data), source: source)
    }

    private static func tencentProduct(_ source: QuotaSource) throws -> String {
        switch source {
        case .tencent: return "personal"
        case .tencentHY: return "personal-hunyuan"
        default: throw QuotaIssue.unsupported
        }
    }

    static func decodeTencent(_ result: Object, source: QuotaSource) throws -> QuotaReading {
        // tccli 直接输出 Response 内的字段，云 API 文档示例则带有 Response 外层。
        let data = result["Response"] as? Object ?? result
        guard let product = data["ProductType"] as? String, product == (try tencentProduct(source)),
              let status = data["PackageStatus"] as? String else { throw QuotaIssue.invalidResponse }
        let percent: Double
        switch status {
        case "active":
            func credits(_ field: String) throws -> Double {
                guard let raw = data[field] as? String, raw.utf8.count <= 64,
                      raw.wholeMatch(of: #/[0-9]+(\.[0-9]+)?/#) != nil,
                      let value = Double(raw), value.isFinite else { throw QuotaIssue.invalidResponse }
                return value
            }
            let total = try credits("TotalCredits")
            let used = try credits("TotalUsed")
            guard total > 0 else { throw QuotaIssue.invalidResponse }
            percent = max(total - used, 0) / total * 100
        case "used_up": percent = 0
        case "isolated", "destroyed", "stopped", "unpurchased": throw QuotaIssue.noQuota
        case "processing", "failed": throw QuotaIssue.unavailable
        default: throw QuotaIssue.invalidResponse
        }
        // 这里只展示整个套餐的剩余比例。套餐到期日、当期截止日都不等于总额度的刷新点。
        return QuotaReading(source: source, fetchedAt: Date(), cycle: QuotaWindow(percent: percent))
    }
}
