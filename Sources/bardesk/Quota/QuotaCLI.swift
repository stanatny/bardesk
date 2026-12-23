import Foundation

enum QuotaCLI {
    typealias Object = [String: Any]

    // Finder 启动的应用没有 shell 配置。只查找约定的安装目录，不运行 shell 或工作区脚本。
    static let searchPaths: [String] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
                home + "/.npm-global/bin", home + "/.bun/bin"]
    }()

    static func executable(for source: QuotaSource) -> URL? {
        let name: String
        var paths = searchPaths
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        switch source {
        case .codex:
            name = "codex"
            paths += [home + "/.codex/packages/standalone/current/bin", "/Applications/Codex.app/Contents/Resources"]
        case .kimi:
            name = "kimi"
            paths.append(home + "/.kimi-code/bin")
        case .antigravity, .antigravityClaude:
            name = "agy"
            paths.append(home + "/.antigravity/bin")
        default: return nil
        }
        for path in paths {
            let url = URL(fileURLWithPath: path).appendingPathComponent(name)
            let target = url.resolvingSymlinksInPath()
            guard FileManager.default.isExecutableFile(atPath: target.path),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: target.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  let uid = (attrs[.ownerAccountID] as? NSNumber)?.uint32Value, uid == getuid() || uid == 0,
                  let mode = attrs[.posixPermissions] as? Int, mode & 0o002 == 0 else { continue }
            return url
        }
        return nil
    }

    static func loginArguments(for source: QuotaSource) -> [String] {
        switch source {
        case .codex, .kimi, .antigravity, .antigravityClaude: return ["login"]
        default: return []
        }
    }

    static func read(_ source: QuotaSource) throws -> [QuotaSource: QuotaReading] {
        guard !source.needsKey else { throw QuotaIssue.unsupported }
        guard let executable = executable(for: source) else { throw QuotaIssue.missingCLI }
        switch source {
        case .codex: return [.codex: try codex(executable)]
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
        return reading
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
