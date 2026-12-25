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
