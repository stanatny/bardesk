import Foundation
import Testing
@testable import bardesk

@Suite("所有显示器上的仪表盘空闲休眠保护")
@MainActor
struct DashboardWakeLockTests {
    @Test("重复开关只申请和释放一次，重新开启时取得新令牌")
    func balancesActivityAcrossUpdates() {
        let process = ActivityRecorder()
        let wakeLock = DashboardWakeLock(processInfo: process)
        wakeLock.update(active: false)
        #expect(!wakeLock.isActive)
        #expect(process.options.isEmpty)
        #expect(process.ended.isEmpty)

        wakeLock.update(active: true)
        wakeLock.update(active: true)
        #expect(wakeLock.isActive)
        #expect(process.options == [[.idleDisplaySleepDisabled, .idleSystemSleepDisabled]])
        #expect(process.ended.isEmpty)

        wakeLock.update(active: false)
        wakeLock.update(active: false)
        #expect(!wakeLock.isActive)
        #expect(process.ended == process.started)

        wakeLock.update(active: true)
        #expect(process.started.count == 2)
        #expect(process.ended.count == 1)
        wakeLock.update(active: false)
        #expect(process.ended == process.started)
    }

    @Test("释放控制器时只结束仍在进行的活动", arguments: [true, false])
    func releasesOnDeinit(activeAtExit: Bool) {
        let process = ActivityRecorder()
        var wakeLock: DashboardWakeLock? = DashboardWakeLock(processInfo: process)
        wakeLock?.update(active: true)
        wakeLock?.update(active: activeAtExit)
        wakeLock = nil
        #expect(process.started.count == 1)
        #expect(process.ended == process.started)
    }
}

private final class ActivityRecorder: DashboardWakeLock.ActivityManaging {
    private(set) var options: [ProcessInfo.ActivityOptions] = []
    private var tokens: [NSObject] = []
    var started: [ObjectIdentifier] { tokens.map(ObjectIdentifier.init) }
    private(set) var ended: [ObjectIdentifier] = []

    func beginActivity(options: ProcessInfo.ActivityOptions, reason: String) -> NSObjectProtocol {
        let token = NSObject()
        self.options.append(options)
        tokens.append(token)
        return token
    }

    func endActivity(_ activity: NSObjectProtocol) {
        ended.append(ObjectIdentifier(activity))
    }
}
