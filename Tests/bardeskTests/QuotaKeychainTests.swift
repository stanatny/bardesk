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
        var added: Attributes = [:]
        var readOverride: (OSStatus, Data?)?
        var addStatus = errSecSuccess
        var changeStatus = errSecSuccess
        var updates: [Attributes] = []
        var deletes = 0

        func copyMatching(_ query: Attributes) -> (OSStatus, Data?) {
            last = query
            return readOverride ?? result
        }
        func add(_ attributes: Attributes) -> OSStatus {
            last = attributes
            added = attributes
            if addStatus == errSecSuccess { result = (errSecSuccess, attributes[kSecValueData as String] as? Data) }
            return addStatus
        }
        func update(_ query: Attributes, values: Attributes) -> OSStatus {
            last = query
            updates.append(values)
            if changeStatus == errSecSuccess { result = (errSecSuccess, values[kSecValueData as String] as? Data) }
            return changeStatus
        }
        func delete(_ query: Attributes) -> OSStatus {
            last = query
            deletes += 1
            return changeStatus
        }
    }

    @Test("不同来源按本地服务和账户隔离，移除不存在的条目可重试",
          arguments: QuotaSource.allCases.filter(\.needsKey))
    func isolated(_ source: QuotaSource) throws {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        try store.save(" demo\n", for: source)
        #expect(fake.last[kSecAttrService as String] as? String == "com.stanatny.bardesk.ai-quota")
        #expect(fake.last[kSecAttrAccount as String] as? String == source.rawValue)
        #expect(fake.last[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(fake.last[kSecUseDataProtectionKeychain as String] as? Bool == false)
        #expect(fake.added[kSecValueData as String] as? Data == Data("demo".utf8))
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
        fake.result = (errSecSuccess, Data("old".utf8))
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

    @Test("即使系统允许更新，读不到原条目也不能覆盖或删除")
    func unreadableOriginal() throws {
        let fake = Fake()
        fake.result = (errSecAuthFailed, nil)
        fake.addStatus = errSecDuplicateItem
        let store = QuotaKeychain.Store(backend: fake)
        #expect(throws: QuotaIssue.keychain) { try store.save("new-input", for: .deepseek) }
        #expect(fake.updates.isEmpty && fake.deletes == 0)
        #expect((fake.last[kSecUseAuthenticationContext as String] as? LAContext)?.interactionNotAllowed == true)
    }

    @Test("另存只访问独立条目，回读错误或返回旧值时不报告成功")
    func requireReadback() async throws {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        let request = QuotaWire.Request(source: .huggingface, action: .save("sample"), slot: .replacement)
        let decoded = try JSONDecoder().decode(QuotaWire.Request.self, from: JSONEncoder().encode(request))
        for status in [errSecAuthFailed, errSecSuccess] {
            fake.readOverride = (status, Data("old".utf8))
            let reply = await decoded.execute(store: store)
            guard case .failure(.keychain) = reply else { Issue.record("Unexpected save success"); return }
            #expect(fake.last[kSecAttrService as String] as? String == "com.stanatny.bardesk.ai-quota.replacement")
            #expect(fake.last[kSecAttrAccount as String] as? String == "huggingface")
            #expect((fake.last[kSecUseAuthenticationContext as String] as? LAContext)?.interactionNotAllowed == true)
            #expect(fake.deletes == 0)
        }
        fake.readOverride = nil
        guard case .done = await decoded.execute(store: store) else { Issue.record("Missing receipt"); return }
    }

    @Test("后台读取不请求交互，检查是否存在只取元数据，主动验证可请求系统授权")
    func access() throws {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        func context() -> LAContext? { fake.last[kSecUseAuthenticationContext as String] as? LAContext }
        #expect(try store.read(.deepseek) == nil)
        fake.result = (errSecSuccess, nil)
        #expect(try store.contains(.deepseek))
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
        #expect(throws: QuotaIssue.keychain) { try store.contains(.deepseek) }
        fake.result = (errSecItemNotFound, nil)
        #expect(try !store.contains(.deepseek))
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
            #expect(throws: QuotaIssue.invalidKey) { try store.contains(source) }
        }
        #expect(fake.last.isEmpty)
    }

    @Test("查询组件仅接受完整的证书或程序指纹")
    func validatePin() throws {
        let pin = String(repeating: "0a", count: 20)
        #expect(try QuotaWire.fingerprint(pin) == pin)
        for bad in ["", String(pin.dropFirst()), pin + "0", pin + "\n", String(repeating: "g", count: 40)] {
            #expect(throws: QuotaIssue.keychain) { try QuotaWire.fingerprint(bad) }
        }
        #expect(throws: QuotaIssue.keychain) { try QuotaWire.fingerprint(nil) }
    }

    @Test("查询组件不把密钥和错误详情带回主程序")
    func serviceReply() async throws {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        let token = "synthetic-private-value"
        fake.result = (errSecSuccess, Data(token.utf8))
        let request = QuotaWire.Request(source: .zhipu, action: .refresh)
        let reply = await request.execute(store: store) { source, key in
            #expect(source == .zhipu && key == token)
            return QuotaReading(source: source, fetchedAt: Date(), week: .init(percent: 65))
        }
        #expect((fake.last[kSecUseAuthenticationContext as String] as? LAContext)?.interactionNotAllowed == true)
        let data = try JSONEncoder().encode(reply)
        #expect(!String(decoding: data, as: UTF8.self).contains(token))
        guard case .reading(let result) = try JSONDecoder().decode(QuotaWire.Reply.self, from: data)
        else { Issue.record("Missing quota"); return }
        #expect(result.source == .zhipu && result.week?.percent == 65)

        let test = QuotaWire.Request(source: .zhipu, action: .verify)
        let error = await test.execute(store: store) { _, _ in throw NSError(domain: token, code: 1) }
        #expect(fake.last[kSecUseAuthenticationContext as String] == nil)
        guard case .failure(.unavailable) = error else { Issue.record("Unexpected error"); return }
        #expect(try !String(decoding: JSONEncoder().encode(error), as: UTF8.self).contains(token))
    }

    @Test("没有权限不联网，不改写条目，命令行账号不能使用钥匙串服务")
    func serviceDenial() async {
        let fake = Fake()
        let store = QuotaKeychain.Store(backend: fake)
        fake.result = (errSecAuthFailed, nil)
        for action in [QuotaWire.Request.Action.refresh, .verify, .inspect] {
            let request = QuotaWire.Request(source: .deepseek, action: action)
            let reply = await request.execute(store: store) { _, _ in
                Issue.record("Queried after denial")
                throw QuotaIssue.unavailable
            }
            guard case .failure(.keychain) = reply else { Issue.record("Wrong error"); return }
        }
        fake.last = [:]
        let invalid = QuotaWire.Request(source: .codex, action: .save("dummy"))
        guard case .failure(.unsupported) = await invalid.execute(store: store)
        else { Issue.record("Unexpected CLI credential request"); return }
        #expect(fake.last.isEmpty && fake.updates.isEmpty && fake.deletes == 0)
    }
}
