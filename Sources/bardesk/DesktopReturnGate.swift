import AppKit
import LocalAuthentication

@MainActor
protocol DesktopReturnAttempt: AnyObject {
    func evaluate(reason: String, completion: @escaping (DesktopReturnGate.Outcome) -> Void)
    func cancel()
}

/// 偏好属于本机用户，跟随全选模式，不写进任何一块屏幕的适配档。
@MainActor
final class DesktopReturnGate {
    enum PasswordStatus { case configured, notSet, unavailable }
    enum Outcome { case success, cancelled, failed }

    private static let key = "app.verifyDesktopReturn"
    private let defaults: UserDefaults
    private let passwordStatus: () -> PasswordStatus
    private let makeAttempt: @MainActor () -> any DesktopReturnAttempt
    private var pending: (any DesktopReturnAttempt)?

    init(defaults: UserDefaults = BardeskDefaults.standard,
         passwordStatus: @escaping () -> PasswordStatus = {
             guard #available(macOS 15, *),
                   let password = LAEnvironment.currentUser.state.userPassword else { return .unavailable }
             return password.isSet ? .configured : .notSet
         },
         makeAttempt: @escaping @MainActor () -> any DesktopReturnAttempt = { SystemReturnAttempt() }) {
        self.defaults = defaults
        self.passwordStatus = passwordStatus
        self.makeAttempt = makeAttempt
    }

    var status: PasswordStatus { passwordStatus() }
    var isPending: Bool { pending != nil }
    var isEnabled: Bool { defaults.bool(forKey: Self.key) && status == .configured }

    /// 未设密码时仍可明确选择直接回桌，避免将来设密码后旧偏好重新生效。
    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        guard !isPending, !enabled || status == .configured else { return false }
        defaults.set(enabled, forKey: Self.key)
        return true
    }

    /// 验证仅用于这一次操作。对话框遮住仪表盘时也不能放行其他返回请求。
    func perform(protected: Bool, reason: String, failure: @escaping () -> Void,
                 action: @escaping () -> Void) {
        guard pending == nil else { return }
        guard protected && isEnabled else { action(); return }
        let attempt = makeAttempt()
        pending = attempt
        attempt.evaluate(reason: reason) { [weak self, weak attempt] result in
            guard let self, let attempt, self.pending === attempt else { return }
            self.pending = nil
            switch result {
            case .success: action()
            case .cancelled: break
            case .failed: failure()
            }
        }
    }

    func cancel() {
        let attempt = pending
        pending = nil
        attempt?.cancel()
    }
}

@MainActor
private final class SystemReturnAttempt: DesktopReturnAttempt {
    private let context = LAContext()

    func evaluate(reason: String, completion: @escaping (DesktopReturnGate.Outcome) -> Void) {
        let policy = LAPolicy.deviceOwnerAuthentication
        guard context.canEvaluatePolicy(policy, error: nil) else {
            completion(.failed)
            return
        }
        NSApp.activate()
        context.evaluatePolicy(policy, localizedReason: reason) { success, error in
            let result: DesktopReturnGate.Outcome
            if success {
                result = .success
            } else if let error = error as? LAError, [.userCancel, .appCancel, .systemCancel].contains(error.code) {
                result = .cancelled
            } else {
                result = .failed
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func cancel() { context.invalidate() }
}
