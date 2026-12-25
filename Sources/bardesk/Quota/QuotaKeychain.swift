import Foundation
import LocalAuthentication
import Security

/// 仅保存用户在浮屏中输入的密钥。本机客户端的登录信息由各自的客户端管理。
enum QuotaKeychain {
    // 只允许固定的两个存储位置，调用方不能指定其他应用的服务或账户。
    enum Slot: String, Codable, Sendable { case original, replacement }

    static let system = Store(backend: SystemBackend())

    // 文件钥匙串的 UI 开关影响整个进程。串行化所有读写，只在同步调用期间关闭，
    // 不跨 await 持锁，也不在用户已禁用交互时擅自开启。
    private static let lock = NSLock()

    static func perform<T>(silently: Bool, _ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        return silently ? try withoutInteraction(body) : try body()
    }

    private static func withoutInteraction<T>(_ body: () throws -> T) throws -> T {
        var allowed = DarwinBoolean(false)
        guard SecKeychainGetUserInteractionAllowed(&allowed) == errSecSuccess else { throw QuotaIssue.keychain }
        if !allowed.boolValue { return try body() }
        guard SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else { throw QuotaIssue.keychain }
        defer { _ = SecKeychainSetUserInteractionAllowed(true) }
        return try body()
    }

    typealias Attributes = [String: Any]

    protocol Backend {
        func copyMatching(_ query: Attributes) -> (OSStatus, Data?)
        func add(_ attributes: Attributes) -> OSStatus
        func update(_ query: Attributes, values: Attributes) -> OSStatus
        func delete(_ query: Attributes) -> OSStatus
    }

    private struct SystemBackend: Backend {
        func copyMatching(_ query: Attributes) -> (OSStatus, Data?) {
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result as? Data)
        }

        func add(_ attributes: Attributes) -> OSStatus {
            SecItemAdd(attributes as CFDictionary, nil)
        }

        func update(_ query: Attributes, values: Attributes) -> OSStatus {
            SecItemUpdate(query as CFDictionary, values as CFDictionary)
        }

        func delete(_ query: Attributes) -> OSStatus {
            SecItemDelete(query as CFDictionary)
        }
    }

    struct Store {
        let backend: any Backend
        var slot: Slot = .original

        private func item(_ source: QuotaSource) throws -> Attributes {
            guard source.needsKey else { throw QuotaIssue.invalidKey }
            // 主动另存时使用独立条目，不复制旧条目，也不改动它的访问控制。
            let service = "com.stanatny.bardesk.ai-quota"
            return [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: slot == .original ? service : service + ".replacement",
                kSecAttrAccount as String: source.rawValue,
                kSecAttrSynchronizable as String: false,
                kSecUseDataProtectionKeychain as String: false
            ]
        }

        private func lookup(
            _ source: QuotaSource, returning attribute: CFString, allowInteraction: Bool = false
        ) throws -> (OSStatus, Data?) {
            var query = try item(source)
            if !allowInteraction {
                let context = LAContext()
                context.interactionNotAllowed = true
                query[kSecUseAuthenticationContext as String] = context
            }
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            query[attribute as String] = true
            return backend.copyMatching(query)
        }

        func contains(_ source: QuotaSource) throws -> Bool {
            switch try lookup(source, returning: kSecReturnAttributes).0 {
            case errSecSuccess: return true
            case errSecItemNotFound: return false
            default: throw QuotaIssue.keychain
            }
        }

        func read(_ source: QuotaSource, allowInteraction: Bool = false) throws -> String? {
            let (status, data) = try lookup(source, returning: kSecReturnData, allowInteraction: allowInteraction)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data, let key = String(data: data, encoding: .utf8)
            else { throw QuotaIssue.keychain }
            return try validated(key)
        }

        private func validated(_ key: String) throws -> String {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.utf8.count <= 4096,
                  trimmed.utf8.allSatisfy({ (0x21...0x7e).contains($0) }) else { throw QuotaIssue.invalidKey }
            return trimmed
        }

        private func write(_ key: String, for source: QuotaSource) throws {
            let query = try item(source)
            let data = Data(key.utf8)
            var attributes = query
            attributes[kSecAttrLabel as String] = "bardesk · \(source.displayName(false))"
            if slot == .replacement {
                attributes[kSecAttrLabel as String] = "bardesk · \(source.displayName(false)) (replacement)"
            }
            attributes[kSecValueData as String] = data
            var status = backend.add(attributes)
            if status == errSecDuplicateItem {
                // 系统可能允许覆盖一个当前无权读取的条目。先确认后台能读，避免损坏旧密钥。
                try QuotaKeychain.withoutInteraction {
                    let (access, previous) = try lookup(source, returning: kSecReturnData)
                    guard access == errSecSuccess, previous != nil else { throw QuotaIssue.keychain }
                }
                status = backend.update(query, values: [kSecValueData as String: data])
            }
            guard status == errSecSuccess else { throw QuotaIssue.keychain }
        }

        // 在同一把锁内按后台刷新规则回读。系统允许写入不等于下一次能静默取出。
        func save(_ key: String, for source: QuotaSource) throws {
            try QuotaKeychain.perform(silently: false) {
                let expected = try validated(key)
                try write(expected, for: source)
                try QuotaKeychain.withoutInteraction {
                    guard try read(source) == expected else { throw QuotaIssue.keychain }
                }
            }
        }

        func remove(_ source: QuotaSource) throws {
            let status = backend.delete(try item(source))
            guard status == errSecSuccess || status == errSecItemNotFound else { throw QuotaIssue.keychain }
        }
    }
}
