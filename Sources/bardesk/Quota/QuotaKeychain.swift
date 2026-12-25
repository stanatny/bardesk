import Foundation
import LocalAuthentication
import Security

/// 仅保存用户在浮屏中输入的密钥。本机客户端的登录信息由各自的客户端管理。
enum QuotaKeychain {
    static let system = Store(backend: SystemBackend())

    // 文件钥匙串的 UI 开关影响整个进程。串行化所有读写，只在同步调用期间关闭，
    // 不跨 await 持锁，也不在用户已禁用交互时擅自开启。
    private static let lock = NSLock()

    static func perform<T>(silently: Bool, _ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        guard silently else { return try body() }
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

        private func item(_ source: QuotaSource) throws -> Attributes {
            guard source.needsKey else { throw QuotaIssue.invalidKey }
            // 沿用旧版本的本地服务和账户，切换查询组件时不复制或重建密钥。
            return [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "com.stanatny.bardesk.ai-quota",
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

        func save(_ key: String, for source: QuotaSource) throws {
            let query = try item(source)
            let data = Data(try validated(key).utf8)
            var attributes = query
            attributes[kSecAttrLabel as String] = "bardesk · \(source.displayName(false))"
            attributes[kSecValueData as String] = data
            var status = backend.add(attributes)
            if status == errSecDuplicateItem {
                // 原地替换，保留访问控制。失败时不能先删除用户的旧密钥。
                status = backend.update(query, values: [kSecValueData as String: data])
            }
            guard status == errSecSuccess else { throw QuotaIssue.keychain }
        }

        func remove(_ source: QuotaSource) throws {
            let status = backend.delete(try item(source))
            guard status == errSecSuccess || status == errSecItemNotFound else { throw QuotaIssue.keychain }
        }
    }
}
