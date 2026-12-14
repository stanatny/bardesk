import Testing
@testable import bardesk

@Suite("屏幕恢复保持隐藏")
struct DashboardPresentationTests {
    @Test("正常启动时显示已连接的绑定屏幕")
    func initialAvailableScreen() {
        var state = DashboardPresentationState()
        state.targetChanged(available: true)
        #expect(state.isVisible)
    }

    @Test("拔屏立即隐藏；插回仅恢复选择，不自动显示")
    func disconnectAndReconnect() {
        var state = DashboardPresentationState()
        state.targetChanged(available: true)
        state.targetChanged(available: false)
        #expect(!state.isVisible)
        state.targetChanged(available: true)
        #expect(!state.isVisible)
        state.setVisible(true)
        #expect(state.isVisible)
    }

    @Test("断屏期间的显示请求不应使插回后自动覆盖")
    func unavailableShowDoesNotArmReconnect() {
        var state = DashboardPresentationState()
        state.targetChanged(available: false)
        state.setVisible(true)
        #expect(!state.isVisible)
        state.targetChanged(available: true)
        #expect(!state.isVisible)
    }

    @Test("主动选择新屏幕后可以显示；手动隐藏不会被尺寸更新撤销")
    func explicitSelectionAndManualHide() {
        var state = DashboardPresentationState()
        state.targetChanged(available: false)
        state.userSelectedTarget()
        #expect(state.isVisible && state.hasTarget)
        state.setVisible(false)
        state.targetChanged(available: true)
        #expect(!state.isVisible)
    }

    @Test("旧的断屏通知延后到达时不能撤销用户已经改选的新屏")
    func delayedDisconnectDoesNotHideNewSelection() {
        var state = DashboardPresentationState()
        state.targetChanged(available: false)
        state.userSelectedTarget()
        let staleLossAccepted = state.acceptTargetChange(nil, current: 20)
        let staleScreenAccepted = state.acceptTargetChange(10, current: 20)
        #expect(!staleLossAccepted)
        #expect(!staleScreenAccepted)
        #expect(state.isVisible && state.hasTarget)
        let currentAccepted = state.acceptTargetChange(20, current: 20)
        #expect(currentAccepted)
        #expect(state.isVisible && state.hasTarget)
        let realLossAccepted = state.acceptTargetChange(nil, current: nil)
        #expect(realLossAccepted)
        #expect(!state.isVisible && !state.hasTarget)
    }
}
