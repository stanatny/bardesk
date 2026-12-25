import Foundation

/// 连接双方先用无敏感内容的消息确认版本。调用者不能指定服务名、请求地址或命令。
@objc(BardeskQuotaServiceProtocol)
protocol QuotaServiceProtocol {
    func handshake(_ reply: @escaping (Int) -> Void)
    func perform(_ data: Data, reply: @escaping (Data) -> Void)
}

enum QuotaWire {
    static let service = "com.stanatny.bardesk.QuotaService"
    static let version = 2
    static let byteLimit = 32 * 1024

    // 只能将完整十六进制指纹插入系统的代码签名要求。
    static func fingerprint(_ value: Any?) throws -> String {
        guard let text = value as? String, text.utf8.count == 40,
              text.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw QuotaIssue.keychain }
        return text
    }

    enum Reply: Codable {
        case present(Bool)
        case reading(QuotaReading)
        case done
        case failure(QuotaIssue)
    }

    struct Request: Codable {
        let source: QuotaSource
        let action: Action
        var slot: QuotaKeychain.Slot = .original

        enum Action: Codable {
            case inspect, refresh, verify, save(String), remove
        }

        func execute(
            store: QuotaKeychain.Store = QuotaKeychain.system,
            fetch: (QuotaSource, String) async throws -> QuotaReading = QuotaAPI.read
        ) async -> Reply {
            guard source.needsKey else { return .failure(.unsupported) }
            let store = QuotaKeychain.Store(backend: store.backend, slot: slot)
            do {
                switch action {
                case .inspect:
                    return .present(try QuotaKeychain.perform(silently: true) { try store.contains(source) })
                case .save(let key):
                    try store.save(key, for: source)
                    return .done
                case .remove:
                    try QuotaKeychain.perform(silently: false) { try store.remove(source) }
                    return .done
                case .refresh, .verify:
                    let interactive: Bool
                    if case .verify = action { interactive = true } else { interactive = false }
                    let key = try QuotaKeychain.perform(silently: !interactive) {
                        try store.read(source, allowInteraction: interactive)
                    }
                    guard let key else { return .failure(.missingKey) }
                    return .reading(try await fetch(source, key))
                }
            } catch {
                // 不把提供商原始响应、钥匙串字节或 NSError 传回主程序。
                return .failure(error as? QuotaIssue ?? .unavailable)
            }
        }
    }
}
