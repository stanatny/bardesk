import Testing
@testable import bardesk

@Suite("开机启动状态", .serialized)
@MainActor
struct LoginItemTests {
    @Test("首次状态关闭，初始化与刷新绝不自动注册")
    func disabledByDefault() {
        let service = LoginItemServiceStub(status: .disabled)
        let controller = LoginItemController(service: service)
        controller.refresh()
        #expect(!controller.isRequested)
        #expect(!controller.requiresApproval)
        #expect(service.registerCalls == 0)
        #expect(service.unregisterCalls == 0)
    }

    @Test("等待系统批准保留启用请求，不错误显示关闭")
    func approvalRemainsRequested() {
        let service = LoginItemServiceStub(status: .requiresApproval)
        let controller = LoginItemController(service: service)
        #expect(controller.isRequested)
        #expect(controller.requiresApproval)
        #expect(service.registerCalls == 0)
        #expect(service.unregisterCalls == 0)
    }

    @Test("只有用户启用才注册，返回待批准时保持请求开启")
    func explicitEnable() {
        let service = LoginItemServiceStub(status: .disabled)
        service.statusAfterRegister = .requiresApproval
        let controller = LoginItemController(service: service)
        controller.setEnabled(true)
        #expect(service.registerCalls == 1)
        #expect(controller.isRequested)
        #expect(controller.requiresApproval)
        #expect(!controller.updateFailed)
    }

    @Test("等待批准也能取消，不重复注册已启用的登录项")
    func cancelOrKeepExistingChoice() {
        let service = LoginItemServiceStub(status: .requiresApproval)
        let controller = LoginItemController(service: service)
        controller.setEnabled(false)
        #expect(service.unregisterCalls == 1)
        #expect(!controller.isRequested)
        service.status = .enabled
        controller.refresh()
        controller.setEnabled(true)
        #expect(controller.isRequested)
        #expect(service.registerCalls == 0)
    }

    @Test("系统设置里的变更只读回显，不重新注册或注销")
    func externalChangesAreReadOnly() {
        let service = LoginItemServiceStub(status: .enabled)
        let controller = LoginItemController(service: service)
        #expect(controller.isRequested)
        service.status = .disabled
        controller.refresh()
        #expect(!controller.isRequested)
        #expect(service.registerCalls == 0)
        #expect(service.unregisterCalls == 0)
        controller.openSettings()
        #expect(service.openSettingsCalls == 1)
        #expect(service.registerCalls == 0)
    }

    @Test("失败回到真实状态并保留错误，不伪装为开启")
    func errorsKeepActualState() {
        let service = LoginItemServiceStub(status: .disabled)
        service.failRegistration = true
        let controller = LoginItemController(service: service)
        controller.setEnabled(true)
        #expect(!controller.isRequested)
        #expect(controller.updateFailed)
        controller.refresh()
        #expect(controller.updateFailed)
        service.status = .enabled
        controller.refresh()
        #expect(controller.isRequested)
        #expect(!controller.updateFailed)
    }
}

@MainActor
private final class LoginItemServiceStub: LoginItemService {
    enum Failure: Error { case unavailable }
    var status: LoginItemStatus
    var statusAfterRegister = LoginItemStatus.enabled
    var failRegistration = false
    private(set) var registerCalls = 0
    private(set) var unregisterCalls = 0
    private(set) var openSettingsCalls = 0

    init(status: LoginItemStatus) { self.status = status }

    func register() throws {
        registerCalls += 1
        if failRegistration { throw Failure.unavailable }
        status = statusAfterRegister
    }

    func unregister() throws {
        unregisterCalls += 1
        status = .disabled
    }

    func openSettings() { openSettingsCalls += 1 }
}
