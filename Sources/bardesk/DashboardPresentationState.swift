/// 仪表盘的显示意图与屏幕可用性分开保存，避免恢复屏幕时覆盖用户的隐藏选择。
struct DashboardPresentationState {
    private(set) var hasTarget = false
    private(set) var isVisible = true

    mutating func targetChanged(available: Bool) {
        hasTarget = available
        if !available { isVisible = false }
    }

    /// 主线程延后送达的绑定通知可能已被用户的新选择替代。
    mutating func acceptTargetChange(_ displayID: UInt32?, current: UInt32?) -> Bool {
        guard displayID == current else { return false }
        targetChanged(available: displayID != nil)
        return true
    }

    mutating func setVisible(_ requested: Bool) {
        isVisible = requested && hasTarget
    }

    mutating func userSelectedTarget() {
        hasTarget = true
        isVisible = true
    }
}
