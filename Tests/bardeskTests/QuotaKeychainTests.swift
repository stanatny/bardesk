import Foundation
import LocalAuthentication
import Security
import Testing
@testable import bardesk

@Suite("额度密钥存储")
struct QuotaKeychainTests {
    /// 只记录模拟请求，绝不读写测试机器的钥匙串。
    private final class Fake: QuotaKeychain.Backend {
        typealias Attributes = QuotaKeychain.Attributes
        var last: Attributes = [:]
        var result: (OSStatus, Data?) = (errSecItemNotFound, nil)
        var addStatus = errSecSuccess
        var changeStatus = errSecSuccess
        var updates: [Attributes] = []
        var deletes = 0

        func copyMatching(_ query: Attributes) -> (OSStatus, Data?) {
            last = query
            return result
        }
        func add(_ attributes: Attributes) -> OSStatus {
            last = attributes
            return addStatus
        }
        func update(_ query: Attributes, values: Attributes) -> OSStatus {
            last = query
            updates.append(values)
            return changeStatus
        }
        func delete(_ query: Attributes) -> OSStatus {
            last = query
            deletes += 1
            return changeStatus
        }
    }

    @Test("不同来源按本地服务和账户隔离，移除不存在的条目可重试",
          arguments: [QuotaSource.zhipu, .deepseek, .openrouter, .huggingface])
    func isolated(_ source: QuotaSource) throws {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        try store.save(" demo\n", for: source)
        #expect(fake.last[kSecAttrService as String] as? String == "com.stanatny.bardesk.ai-quota")
        #expect(fake.last[kSecAttrAccount as String] as? String == source.rawValue)
        #expect(fake.last[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(fake.last[kSecUseDataProtectionKeychain as String] as? Bool == false)
        #expect(fake.last[kSecValueData as String] as? Data == Data("demo".utf8))
        fake.changeStatus = errSecItemNotFound
        try store.remove(source)
        #expect(fake.last[kSecAttrAccount as String] as? String == source.rawValue)
        #expect(fake.last[kSecValueData as String] == nil)
        fake.changeStatus = errSecAuthFailed
        #expect(throws: QuotaIssue.self) { try store.remove(source) }
    }

    @Test("保存遇到重复时只更新密钥内容，失败不删除或重建旧条目")
    func replace() throws {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        fake.addStatus = errSecDuplicateItem
        try store.save("replacement", for: .zhipu)
        #expect(fake.updates.count == 1)
        #expect(fake.updates.first?.count == 1)
        #expect(fake.updates.first?[kSecValueData as String] as? Data == Data("replacement".utf8))
        #expect(fake.last[kSecAttrAccount as String] as? String == "zhipu")
        fake.changeStatus = errSecAuthFailed
        #expect(throws: QuotaIssue.self) { try store.save("other", for: .zhipu) }
        fake.addStatus = errSecInteractionNotAllowed
        #expect(throws: QuotaIssue.self) { try store.save("other", for: .zhipu) }
        #expect(fake.updates.count == 2)
        #expect(fake.deletes == 0)
    }

    @Test("后台读取不请求交互，检查是否存在只取元数据，主动验证可请求系统授权")
    func access() throws {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        func context() -> LAContext? { fake.last[kSecUseAuthenticationContext as String] as? LAContext }
        #expect(try store.read(.deepseek) == nil)
        fake.result = (errSecSuccess, nil)
        #expect(store.contains(.deepseek))
        #expect(fake.last[kSecReturnAttributes as String] as? Bool == true)
        #expect(fake.last[kSecReturnData as String] == nil)
        #expect(context()?.interactionNotAllowed == true)
        fake.result = (errSecSuccess, Data("example".utf8))
        #expect(try store.read(.deepseek) == "example")
        #expect(fake.last[kSecReturnData as String] as? Bool == true)
        #expect(context()?.interactionNotAllowed == true)
        #expect(try store.read(.deepseek, allowInteraction: true) == "example")
        #expect(context() == nil)
        fake.result = (errSecInteractionNotAllowed, nil)
        #expect(throws: QuotaIssue.self) { try store.read(.deepseek) }
        #expect(!store.contains(.deepseek))
    }

    @Test("拒绝无效密钥和客户端登录来源，且不发送钥匙串请求")
    func invalidInput() {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        for key in [" \t", "ab\r\ncd", "x y", "x\0y", String(repeating: "x", count: 4097)] {
            #expect(throws: QuotaIssue.self) { try store.save(key, for: .deepseek) }
        }
        for source in [QuotaSource.codex, .kimi, .antigravity, .antigravityClaude] {
            #expect(throws: QuotaIssue.self) { try store.save("example", for: source) }
            #expect(throws: QuotaIssue.self) { try store.remove(source) }
            #expect(!store.contains(source))
        }
        #expect(fake.last.isEmpty)
    }
}
