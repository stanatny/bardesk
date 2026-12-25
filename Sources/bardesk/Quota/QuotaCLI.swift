import Foundation

enum QuotaCLI {
    typealias Object = [String: Any]

    static func executable(for source: QuotaSource) -> URL? {
        let locator = QuotaCLILocator()
        return locator.locate(source, custom: locator.saved(source))
    }

    static func runtimePath(_ executable: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [executable.deletingLastPathComponent().path, home + "/.local/bin",
                "/opt/homebrew/bin", "/usr/local/bin", home + "/.npm-global/bin", home + "/.bun/bin",
                "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
    }

    static func loginArguments(for source: QuotaSource) -> [String] {
        switch source {
        case .traeX: return ["login", "--sso"]
        case .arkCoding, .arkAgent: return ["auth", "login", "volc-sso"]
        case .codex, .kimi, .copilot, .antigravity, .antigravityClaude: return ["login"]
        default: return []
        }
    }

    static func read(_ source: QuotaSource, using selected: URL? = nil) throws -> [QuotaSource: QuotaReading] {
        guard !source.needsKey else { throw QuotaIssue.unsupported }
        guard let url = selected ?? executable(for: source),
              let executable = QuotaCLILocator.validated(url, for: source) else { throw QuotaIssue.missingCLI }
        switch source {
        case .traeX: return [source: try trae(executable, source: source)]
        case .codex: return [.codex: try codex(executable)]
        case .tencent, .tencentHY: return [source: try tencent(executable, source: source)]
        case .arkCoding, .arkAgent: return [source: try ark(executable, source: source)]
        case .copilot: return [.copilot: try copilot(executable)]
        case .kimi: return [.kimi: try kimi(executable)]
        case .antigravity, .antigravityClaude: return try antigravity(executable)
        default: throw QuotaIssue.unsupported
        }
    }

    static func json(_ data: Data) throws -> Object {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? Object else {
            throw QuotaIssue.invalidResponse
        }
        return object
    }

    static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else {
            return nil
        }
        return n.doubleValue
    }

    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let parser = ISO8601DateFormatter()
        if let date = parser.date(from: text) { return date }
        parser.formatOptions.insert(.withFractionalSeconds)
        return parser.date(from: text)
    }

    private static func codex(_ executable: URL) throws -> QuotaReading {
        let process = try QuotaCLIProcess(executable, arguments: ["app-server", "--stdio"], interactive: true)
        defer { process.stop() }

        func rpc(_ id: Int, _ method: String, _ params: Object = [:]) throws -> Object {
            try process.write(["id": id, "method": method, "params": params])
            while true {
                let response = try process.line()
                guard number(response["id"]) == Double(id), response["method"] == nil else { continue }
                if let error = response["error"] as? Object {
                    let message = (error["message"] as? String)?.lowercased() ?? ""
                    if ["unauthorized", "not logged in", "sign in", "401", "403"].contains(where: message.contains) {
                        throw QuotaIssue.signIn
                    }
                    if ["network", "connect", "timed out"].contains(where: message.contains) { throw QuotaIssue.network }
                    throw QuotaIssue.unavailable
                }
                guard let result = response["result"] as? Object else { throw QuotaIssue.invalidResponse }
                return result
            }
        }

        _ = try rpc(1, "initialize", [
            "clientInfo": ["name": "bardesk", "title": "bardesk", "version": "1.0.0"],
            "capabilities": ["experimentalApi": true, "requestAttestation": false]
        ])
        try process.write(["method": "initialized", "params": Object()])
        let info = try rpc(2, "account/read", ["refreshToken": false])
        guard let account = info["account"] as? Object, account["type"] as? String != "apiKey" else {
            throw QuotaIssue.signIn
        }
        return try decodeCodex(rpc(3, "account/rateLimits/read"))
    }

    static func decodeCodex(_ result: Object) throws -> QuotaReading {
        let map = result["rateLimitsByLimitId"] as? Object ?? [:]
        let value = map.isEmpty ? result["rateLimits"] : map["codex"]
        guard let limits = value as? Object, (limits["limitId"] as? String ?? "codex") == "codex" else {
            throw QuotaIssue.invalidResponse
        }
        var reading = QuotaReading(source: .codex, fetchedAt: Date())
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? Object, let used = number(window["usedPercent"]), used >= 0 else { continue }
            let reset = number(window["resetsAt"]).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
            let quota = QuotaWindow(percent: max(0, 100 - used), reset: reset)
            switch number(window["windowDurationMins"]) {
            case 300: reading.session = quota
            case 10_080: reading.week = quota
            default: continue
            }
        }
        guard reading.session != nil || reading.week != nil else { throw QuotaIssue.invalidResponse }
        reading.codexCredits = codexCredits(limits["credits"] as? Object)
        return reading
    }

    // 积分是可选读数。字段缺失或格式异常时保留有效的周期额度，不能把未知余额补成零。
    private static func codexCredits(_ credits: Object?) -> Decimal? {
        guard let credits, credits["unlimited"] as? Bool != true else { return nil }
        let value: Decimal?
        if let text = credits["balance"] as? String {
            value = try? QuotaAPI.amount(text)
        } else if let n = credits["balance"] as? NSNumber, number(n) != nil {
            value = Decimal(string: n.stringValue, locale: Locale(identifier: "en_US_POSIX"))
        } else {
            return nil
        }
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func antigravity(_ executable: URL) throws -> [QuotaSource: QuotaReading] {
        let process = try QuotaCLIProcess(executable, arguments: ["usage", "--json"])
        defer { process.stop() }
        let result = try process.finish()
        guard result.status == 0 else {
            let check = try QuotaCLIProcess(executable, arguments: ["login", "--status"], timeout: 6)
            defer { check.stop() }
            if try check.finish().status == 1 { throw QuotaIssue.signIn }
            throw QuotaIssue.unavailable
        }
        return try decodeAntigravity(json(result.data))
    }

    static func decodeAntigravity(_ result: Object) throws -> [QuotaSource: QuotaReading] {
        let data: Object
        if let command = result["command"] as? Object {
            guard result["status"] as? String == "SUCCESS", number(result["num_turns"]) == 0,
                  command["name"] as? String == "usage", let body = command["data"] as? Object else {
                throw QuotaIssue.invalidResponse
            }
            data = body
        } else {
            data = result["data"] as? Object ?? result
        }
        guard let groups = data["groups"] as? [Object] else { throw QuotaIssue.invalidResponse }
        let fetchedAt = Date()
        var readings: [QuotaSource: QuotaReading] = [:]
        for group in groups {
            let source: QuotaSource
            switch (group["name"] as? String)?.lowercased() {
            case "gemini models": source = .antigravity
            case "claude and gpt models": source = .antigravityClaude
            default: continue
            }
            guard let rows = group["buckets"] as? [Object] else { continue }
            var reading = QuotaReading(source: source, fetchedAt: fetchedAt)
            for row in rows {
                guard let remaining = number(row["remaining_fraction"] ?? row["remainingFraction"]),
                      (0...1).contains(remaining) else { continue }
                let raw = row["reset_time"] ?? row["resetTime"]
                let reset = date(raw)
                let inactive = reset.map { $0.timeIntervalSince1970 <= 0 } ??
                    ((raw == nil || raw is NSNull || raw as? String == "") && remaining == 1)
                let window = QuotaWindow(percent: remaining * 100, reset: inactive ? nil : reset, inactive: inactive)
                switch row["window"] as? String {
                case "5h": reading.session = window
                case "weekly": reading.week = window
                default: continue
                }
            }
            if reading.session != nil || reading.week != nil { readings[source] = reading }
        }
        guard !readings.isEmpty else { throw QuotaIssue.invalidResponse }
        return readings
    }
}
