import Foundation

/// 已保存的密钥不经过 XPC 返回。按次连接不保留密钥、查询结果或常驻进程。
enum QuotaCredentials {
    static func contains(_ source: QuotaSource) async throws -> Bool {
        guard case .present(let value) = try await send(.inspect, source) else { throw QuotaIssue.keychain }
        return value
    }

    static func query(_ source: QuotaSource, verifying: Bool) async throws -> QuotaReading {
        guard case .reading(let result) = try await send(verifying ? .verify : .refresh, source),
              result.source == source else { throw QuotaIssue.invalidResponse }
        return result
    }

    static func save(_ key: String, for source: QuotaSource) async throws {
        guard case .done = try await send(.save(key), source) else { throw QuotaIssue.keychain }
    }

    static func remove(_ source: QuotaSource) async throws {
        guard case .done = try await send(.remove, source) else { throw QuotaIssue.keychain }
    }

    private static func send(_ action: QuotaWire.Request.Action, _ source: QuotaSource) async throws -> QuotaWire.Reply {
        guard source.needsKey else { throw QuotaIssue.unsupported }
        try Task.checkCancellation()
        let request = QuotaWire.Request(source: source, action: action)
        let info = Bundle.main.infoDictionary
        let result: QuotaWire.Reply
        if info?["BardeskDevelopmentBuild"] as? Bool == true {
            // 本地开发包未签发行证书。发行包缺少服务、版本不符或签名失败时不回退。
            result = await request.execute()
        } else {
            let pin = try QuotaWire.fingerprint(info?["BardeskQuotaServiceHash"])
            let connection = NSXPCConnection(serviceName: QuotaWire.service)
            connection.setCodeSigningRequirement("identifier \"\(QuotaWire.service)\" and cdhash H\"\(pin)\"")
            connection.remoteObjectInterface = NSXPCInterface(with: QuotaServiceProtocol.self)
            connection.interruptionHandler = { [weak connection] in connection?.invalidate() }
            connection.resume()
            defer { connection.invalidate() }

            // 收到通过系统签名校验的回包后，才允许发送用户输入的密钥。
            let version: Int = try await call(connection) { $0.handshake($1) }
            guard version == QuotaWire.version else { throw QuotaIssue.keychain }
            try Task.checkCancellation()
            let payload = try JSONEncoder().encode(request)
            guard payload.count <= QuotaWire.byteLimit else { throw QuotaIssue.invalidKey }
            let data: Data = try await call(connection) { $0.perform(payload, reply: $1) }
            guard data.count <= QuotaWire.byteLimit,
                  let decoded = try? JSONDecoder().decode(QuotaWire.Reply.self, from: data)
            else { throw QuotaIssue.keychain }
            result = decoded
        }
        if case .failure(let issue) = result { throw issue }
        return result
    }

    private static func call<T>(
        _ connection: NSXPCConnection,
        _ invoke: (QuotaServiceProtocol, @escaping (T) -> Void) -> Void
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
                continuation.resume(throwing: QuotaIssue.keychain)
            }
            guard let service = proxy as? QuotaServiceProtocol else {
                continuation.resume(throwing: QuotaIssue.keychain)
                return
            }
            invoke(service) { continuation.resume(returning: $0) }
        }
    }
}
