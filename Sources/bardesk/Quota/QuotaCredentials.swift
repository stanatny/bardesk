import Foundation

/// 已保存的密钥不经过 XPC 返回。按次连接不保留密钥、查询结果或常驻进程。
enum QuotaCredentials {
    enum SaveFailure: Error { case canReplace }

    // 偏好只记每个来源当前使用哪个条目。删除新条目后也不再自动读回旧密钥。
    private static func routeKey(_ source: QuotaSource) -> String { "quota.replacement." + source.rawValue }

    static func slot(for source: QuotaSource, defaults: UserDefaults = BardeskDefaults.standard) -> QuotaKeychain.Slot {
        defaults.bool(forKey: routeKey(source)) ? .replacement : .original
    }

    static func contains(_ source: QuotaSource) async throws -> Bool {
        guard case .present(let value) = try await send(.inspect, source) else { throw QuotaIssue.keychain }
        return value
    }

    static func query(_ source: QuotaSource, verifying: Bool) async throws -> QuotaReading {
        let slot = slot(for: source)
        let reply = try await QuotaAuthorization.shared.read(source, verifying: verifying, slot: slot) { action in
            try await exchange(action, source, slot: slot)
        }
        if case .failure(let issue) = reply { throw issue }
        guard case .reading(let result) = reply,
              result.source == source else { throw QuotaIssue.invalidResponse }
        return result
    }

    static func save(
        _ key: String, for source: QuotaSource, asReplacement: Bool = false,
        defaults: UserDefaults = BardeskDefaults.standard,
        submit: (QuotaWire.Request) async throws -> QuotaWire.Reply = transmit
    ) async throws {
        guard source.needsKey else { throw QuotaIssue.unsupported }
        let target = asReplacement ? .replacement : slot(for: source, defaults: defaults)
        let reply = try await submit(.init(source: source, action: .save(key), slot: target))
        switch reply {
        case .done:
            // 组件已完成写入和回读验证。拒绝、签名错误和连接中断均不得改变路由。
            if asReplacement { defaults.set(true, forKey: routeKey(source)) }
        case .failure(.keychain) where target == .original:
            throw SaveFailure.canReplace
        case .failure(let issue): throw issue
        default: throw QuotaIssue.keychain
        }
    }

    static func remove(_ source: QuotaSource) async throws {
        guard case .done = try await send(.remove, source) else { throw QuotaIssue.keychain }
    }

    private static func send(_ action: QuotaWire.Request.Action, _ source: QuotaSource) async throws -> QuotaWire.Reply {
        let result = try await exchange(action, source)
        if case .failure(let issue) = result { throw issue }
        return result
    }

    // 传输、验签和协议失败一律抛出，不能据此请求用户授权。
    private static func exchange(_ action: QuotaWire.Request.Action, _ source: QuotaSource,
                                 slot: QuotaKeychain.Slot? = nil) async throws -> QuotaWire.Reply {
        try await transmit(.init(source: source, action: action, slot: slot ?? self.slot(for: source)))
    }

    private static func transmit(_ request: QuotaWire.Request) async throws -> QuotaWire.Reply {
        guard request.source.needsKey else { throw QuotaIssue.unsupported }
        try Task.checkCancellation()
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

/// 迁移旧条目时，静默读取可能被钥匙串拒绝。每个来源对同一查询组件只主动申请一次。
@MainActor
final class QuotaAuthorization {
    typealias Exchange = @MainActor (QuotaWire.Request.Action) async throws -> QuotaWire.Reply
    static let shared = QuotaAuthorization(
        defaults: BardeskDefaults.standard,
        service: try? QuotaWire.fingerprint(Bundle.main.infoDictionary?["BardeskQuotaServiceHash"])
    )

    private let defaults: UserDefaults
    private let service: String?
    private var pending: [String: Task<QuotaWire.Reply, Error>] = [:]

    init(defaults: UserDefaults, service: String?) {
        self.defaults = defaults
        self.service = service
    }

    func read(_ source: QuotaSource, verifying: Bool, slot: QuotaKeychain.Slot = .original,
              exchange: @escaping Exchange) async throws -> QuotaWire.Reply {
        guard source.needsKey else { throw QuotaIssue.unsupported }
        try Task.checkCancellation()
        let key = "quota.authorizationAttempt." + source.rawValue + (slot == .original ? "" : ".replacement")
        if let task = pending[key] { return try await task.value }
        if !verifying {
            let reply = try await exchange(.refresh)
            // 仅接受通过双向签名校验的组件返回的钥匙串错误。未配置、网络错误等不弹窗。
            guard case .failure(.keychain) = reply, let service else { return reply }
            if let task = pending[key] { return try await task.value }
            guard defaults.string(forKey: key) != service else { return reply }
            try Task.checkCancellation()
        }

        // 多屏共用同一次授权和读数。不同来源的系统交互由组件内的钥匙串锁串行执行。
        // 偏好只记录组件标识。即使拒绝也不反复打扰，设置内仍可主动重试。
        let task = Task { @MainActor in try await exchange(.verify) }
        pending[key] = task
        defer { pending[key] = nil }
        let reply = try await task.value
        if let service { defaults.set(service, forKey: key) }
        return reply
    }
}
