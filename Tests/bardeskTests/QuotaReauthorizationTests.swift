import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("AI 额度钥匙串重新授权")
struct QuotaReauthorizationTests {
    private func makeDraft() -> QuotaDraft {
        let draft = QuotaDraft(identity: .init(displayID: 123, uuid: "reauthorization"), profile: DisplayProfile())
        draft.select(.zhipu, enabled: true)
        return draft
    }

    @Test("静默检查被拒时，允许留空测试，确认前不展示已保存或允许删除")
    func retryWithoutReplacing() async {
        let draft = makeDraft()
        let setup = QuotaSetup(source: .zhipu)
        #expect(!setup.canTest)
        await setup.inspect { source in
            #expect(source == .zhipu)
            throw QuotaIssue.keychain
        }
        #expect(setup.canTest && setup.canTryStoredKey && !setup.saved)
        await setup.remove(draft, erase: { _ in Issue.record("Deleted an unconfirmed key") })
        #expect(!setup.removed)

        await setup.verify(draft, query: { _, _, _ in throw QuotaIssue.keychain },
                           save: { _, _ in Issue.record("Saved after denial") })
        #expect(setup.issue == .keychain && setup.canTest && !setup.saved)
        #expect(draft.pending == [.zhipu])

        await setup.verify(draft, query: { source, candidate, cli in
            #expect(source == .zhipu && candidate == nil && cli == nil)
            return [.zhipu: .init(source: .zhipu, fetchedAt: Date())]
        }, save: { _, _ in Issue.record("Overwrote an existing key") })
        #expect(setup.saved && setup.verified && setup.key.isEmpty)
        #expect(draft.preferences.access(.zhipu) == .direct)
    }

    @Test("只有明确不存在才要求输入密钥，主动测试也可能确认条目已移除")
    func missingKey() async {
        let draft = makeDraft()
        let setup = QuotaSetup(source: .zhipu)
        await setup.inspect { _ in true }
        #expect(setup.saved && setup.canTest)
        await setup.inspect { _ in throw QuotaIssue.keychain }
        #expect(!setup.saved && setup.canTest)
        await setup.verify(draft, query: { _, _, _ in throw QuotaIssue.missingKey },
                           save: { _, _ in Issue.record("Saved a missing key") })
        #expect(!setup.canTest && !setup.saved && setup.issue == .missingKey)
        await setup.inspect { _ in false }
        #expect(!setup.canTest && !setup.canTryStoredKey)
        setup.key = "example"
        #expect(setup.canTest && !setup.saved)
    }
}

@MainActor
@Suite("已连接来源的首次钥匙串授权")
struct QuotaAuthorizationTests {
    @Test("各密钥独立授权并直接使用验证读数，正常读取不触发交互")
    func recoverStoredKeys() async throws {
        let name = "bardesk.tests.authorization." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = QuotaAuthorization(defaults: defaults, service: "helper")
        for source in QuotaSource.allCases where source.needsKey {
            let reading = QuotaReading(source: source, fetchedAt: Date(), remaining: 53)
            var calls = 0
            let result = try await gate.read(source, verifying: false) { action in
                calls += 1
                if case .refresh = action { return .failure(.keychain) }
                guard case .verify = action else { Issue.record("Unexpected action"); return .failure(.invalidKey) }
                return .reading(reading)
            }
            guard case .reading(let value) = result else { Issue.record("Missing reading"); return }
            #expect(value == reading && calls == 2)
            _ = try await gate.read(source, verifying: false) { action in
                if case .refresh = action { return .reading(reading) }
                Issue.record("Unexpected repeat prompt")
                return .failure(.keychain)
            }
        }
    }

    @Test("拒绝后跨重启不再弹，保留手动测试，更换查询组件后可重新申请")
    func denialAndRetry() async throws {
        let name = "bardesk.tests.authorization." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var prompts = 0
        let deny: QuotaAuthorization.Exchange = { action in
            if case .verify = action { prompts += 1 }
            return .failure(.keychain)
        }
        for _ in 0..<3 {
            let gate = QuotaAuthorization(defaults: defaults, service: "same")
            let result = try await gate.read(.huggingface, verifying: false, exchange: deny)
            guard case .failure(.keychain) = result else { Issue.record("Unexpected success"); return }
        }
        #expect(prompts == 1)
        let same = QuotaAuthorization(defaults: defaults, service: "same")
        _ = try await same.read(.huggingface, verifying: true, exchange: deny)
        #expect(prompts == 2)
        let changed = QuotaAuthorization(defaults: defaults, service: "changed")
        _ = try await changed.read(.huggingface, verifying: false, exchange: deny)
        #expect(prompts == 3)
    }

    @Test("不为网络、缺密钥、无效密钥、未签名调试包或握手失败请求授权")
    func noSpuriousPrompts() async throws {
        let name = "bardesk.tests.authorization." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = QuotaAuthorization(defaults: defaults, service: "helper")
        for issue in [QuotaIssue.network, .missingKey, .invalidKey, .rateLimited] {
            _ = try await gate.read(.deepseek, verifying: false) { action in
                guard case .refresh = action else { Issue.record("Unexpected prompt"); return .failure(.keychain) }
                return .failure(issue)
            }
        }
        var calls = 0
        do {
            _ = try await gate.read(.deepseek, verifying: false) { _ in
                calls += 1
                throw QuotaIssue.keychain
            }
            Issue.record("Expected transport failure")
        } catch { #expect(error as? QuotaIssue == .keychain) }
        #expect(calls == 1)
        let debug = QuotaAuthorization(defaults: defaults, service: nil)
        _ = try await debug.read(.deepseek, verifying: false) { action in
            if case .verify = action { Issue.record("Unexpected prompt") }
            return .failure(.keychain)
        }
        #expect(defaults.persistentDomain(forName: name)?.isEmpty != false)
    }

    @Test("两个屏幕同时查询只申请一次，均取得同一读数")
    func sharedPrompt() async throws {
        let name = "bardesk.tests.authorization." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = QuotaAuthorization(defaults: defaults, service: "helper")
        let reading = QuotaReading(source: .zhipu, fetchedAt: Date(), remaining: 33)
        var continuation: CheckedContinuation<Void, Never>?
        var prompts = 0
        let exchange: QuotaAuthorization.Exchange = { action in
            if case .refresh = action { return .failure(.keychain) }
            prompts += 1
            guard prompts == 1 else { return .failure(.keychain) }
            await withCheckedContinuation { continuation = $0 }
            return .reading(reading)
        }
        let first = Task { try await gate.read(.zhipu, verifying: false, exchange: exchange) }
        while continuation == nil { await Task.yield() }
        // 当前主线程任务先加入已有授权，等它挂起后才恢复第一个请求。
        Task { @MainActor in continuation?.resume() }
        let second = try await gate.read(.zhipu, verifying: false, exchange: exchange)
        for reply in [try await first.value, second] {
            guard case .reading(let result) = reply else { Issue.record("Missing reading"); return }
            #expect(result == reading)
        }
        #expect(prompts == 1)
    }
}
