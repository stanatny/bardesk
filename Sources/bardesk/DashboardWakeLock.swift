import Foundation

/// 所有显示器共用一份空闲休眠保护，不改变系统设置或模拟用户活动。
@MainActor
final class DashboardWakeLock {
    protocol ActivityManaging {
        func beginActivity(options: ProcessInfo.ActivityOptions, reason: String) -> NSObjectProtocol
        func endActivity(_ activity: NSObjectProtocol)
    }

    private let processInfo: any ActivityManaging
    private var activity: NSObjectProtocol?
    private(set) var isActive = false

    init(processInfo: any ActivityManaging = ProcessInfo.processInfo) {
        self.processInfo = processInfo
    }

    func update(active: Bool) {
        guard active != isActive else { return }
        if active {
            activity = processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
                reason: "Showing the bardesk dashboard on all displays"
            )
        } else if let activity {
            processInfo.endActivity(activity)
            self.activity = nil
        }
        isActive = active
    }

    deinit {
        if let activity { processInfo.endActivity(activity) }
    }
}

extension ProcessInfo: DashboardWakeLock.ActivityManaging {}
