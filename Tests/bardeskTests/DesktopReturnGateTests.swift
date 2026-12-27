import AppKit
import Testing
@testable import bardesk

@MainActor
@Suite("全选回桌验证")
struct DesktopReturnGateTests {
    private final class Attempt: DesktopReturnAttempt {
        var completion: ((DesktopReturnGate.Outcome) -> Void)?
        var cancelled = false
        func evaluate(reason: String, completion: @escaping (DesktopReturnGate.Outcome) -> Void) {
            #expect(!reason.isEmpty)
            self.completion = completion
        }
        func cancel() { cancelled = true }
    }

    @MainActor
    private final class Scenario {
        let name = "bardesk.tests.return.\(UUID())"
        lazy var defaults = UserDefaults(suiteName: name)!
        var status = DesktopReturnGate.PasswordStatus.configured
        var attempts: [Attempt] = []
        var actions: [String] = []
        var failures = 0
        lazy var gate = DesktopReturnGate(defaults: defaults, passwordStatus: { [unowned self] in self.status },
                                          makeAttempt: { [unowned self] in
            let attempt = Attempt()
            self.attempts.append(attempt)
            return attempt
        })

        func request(_ action: String, protected: Bool = true) {
            gate.perform(protected: protected, reason: "Test", failure: { self.failures += 1 }) {
                self.actions.append(action)
            }
        }

        func clear() { defaults.removePersistentDomain(forName: name) }
    }

    @Test("默认关闭、开关持久化，未显示全选时不弹出验证")
    func preference() {
        let s = Scenario()
        defer { s.clear() }
        #expect(!s.gate.isEnabled)
        s.request("default")
        s.gate.setEnabled(true)
        let reopened = DesktopReturnGate(defaults: s.defaults, passwordStatus: { .configured })
        #expect(reopened.isEnabled)
        s.request("single", protected: false)
        #expect(s.attempts.isEmpty)
        #expect(s.actions == ["default", "single"])
        reopened.setEnabled(false)
        #expect(!s.gate.isEnabled)
    }

    @Test("未设置密码或不支持时，即便之前勾选也不阻止返回")
    func unavailable() {
        let s = Scenario()
        defer { s.clear() }
        s.gate.setEnabled(true)
        for status in [DesktopReturnGate.PasswordStatus.notSet, .unavailable] {
            s.status = status
            #expect(!s.gate.isEnabled)
            s.request("return")
        }
        #expect(s.actions.count == 2 && s.attempts.isEmpty)
    }

    @Test("一次只处理一个请求，拒绝、取消或过期回调不得执行原动作")
    func exactlyOnce() throws {
        let s = Scenario()
        defer { s.clear() }
        s.gate.setEnabled(true)
        s.request("first")
        s.request("second")
        s.gate.setEnabled(false)
        #expect(s.gate.isEnabled && s.gate.isPending && s.attempts.count == 1)
        let first = try #require(s.attempts.first)
        first.completion?(.cancelled)
        #expect(!s.gate.isPending && s.actions.isEmpty && s.failures == 0)
        s.request("failed")
        s.attempts.last?.completion?(.failed)
        #expect(s.actions.isEmpty && s.failures == 1)
        s.request("beforeDisconnect")
        let invalidated = try #require(s.attempts.last)
        s.gate.cancel()
        #expect(invalidated.cancelled && !s.gate.isPending)
        s.request("approved")
        invalidated.completion?(.success)
        first.completion?(.success)
        #expect(s.gate.isPending && s.actions.isEmpty)
        s.attempts.last?.completion?(.success)
        s.attempts.last?.completion?(.success)
        #expect(s.actions == ["approved"] && !s.gate.isPending && s.attempts.count == 4)
    }

    @Test("明确选直接回桌会清除旧偏好，无密码时不能选验证后回桌")
    func clearWhileUnavailable() {
        let s = Scenario()
        defer { s.clear() }
        for status in [DesktopReturnGate.PasswordStatus.notSet, .unavailable] {
            #expect(s.gate.setEnabled(true))
            s.status = status
            #expect(!s.gate.setEnabled(true))
            #expect(s.gate.setEnabled(false))
            s.status = .configured
            #expect(!s.gate.isEnabled)
        }
    }
}
