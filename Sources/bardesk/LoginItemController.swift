import Foundation
import ServiceManagement

/// 登录项的系统状态；等待系统批准仍表示用户已请求启用，不能显示成关闭。
enum LoginItemStatus: Equatable {
    case disabled
    case enabled
    case requiresApproval
    case unavailable
}

/// 系统写操作只从用户动作进入；测试使用替身，不修改本机登录项。
@MainActor
protocol LoginItemService {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    func openSettings()
}

@MainActor
final class SystemLoginItemService: LoginItemService {
    var status: LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .notRegistered: return .disabled
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .unavailable
        @unknown default: return .unavailable
        }
    }

    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// 初始化与恢复焦点只读系统状态；没有“启动时默认注册”的隐含动作。
@MainActor
final class LoginItemController {
    private let service: any LoginItemService
    private(set) var status: LoginItemStatus
    private(set) var updateFailed = false
    private(set) var lastErrorDescription: String?

    init(service: any LoginItemService) {
        self.service = service
        status = service.status
    }

    var isRequested: Bool { status == .enabled || status == .requiresApproval }
    var requiresApproval: Bool { status == .requiresApproval }

    func refresh() {
        let previous = status
        status = service.status
        if status != previous {
            updateFailed = false
            lastErrorDescription = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        updateFailed = false
        lastErrorDescription = nil
        guard enabled != isRequested else { return }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            status = service.status
            updateFailed = enabled != isRequested
        } catch {
            status = service.status
            updateFailed = true
            lastErrorDescription = error.localizedDescription
        }
    }

    func openSettings() { service.openSettings() }
}
