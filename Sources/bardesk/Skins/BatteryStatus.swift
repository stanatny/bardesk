import SwiftUI

/// 两套皮肤共用同一个状态，避免图标与副文案相互矛盾。
enum BatteryStatus: Equatable {
    case unknown, noBattery, charging, pluggedIn, full, onBattery

    var symbol: String {
        switch self {
        case .unknown: return "questionmark"
        case .charging: return "bolt.fill"
        case .onBattery: return "arrow.down"
        case .full: return "battery.100percent"
        case .pluggedIn, .noBattery: return "powerplug.fill"
        }
    }

    var title: L10nKey {
        switch self {
        case .unknown: return .unavailable
        case .noBattery, .pluggedIn: return .batteryOnAC
        case .charging: return .batteryCharging
        case .full: return .batteryFull
        case .onBattery: return .batteryOnBattery
        }
    }
}

extension BatteryMetrics {
    var displayedPercent: Int? {
        isAvailable && hasBattery && (0...100).contains(percent) ? percent : nil
    }

    var status: BatteryStatus {
        guard isAvailable else { return .unknown }
        guard hasBattery else { return .noBattery }
        guard let displayedPercent else { return .unknown }
        if isCharging { return .charging }
        if !isOnAC { return .onBattery }
        // 系统可能在低于 100% 时标记已充满，不据此推测充电上限或暂停原因。
        return isFull && displayedPercent == 100 ? .full : .pluggedIn
    }

    func caption(_ l10n: L10nTable) -> String {
        switch status {
        case .unknown: return l10n.t(.unavailable)
        case .noBattery: return l10n.t(.batteryCaptionNoBattery)
        case .pluggedIn: return l10n.t(.batteryNotCharging)
        case .full: return l10n.t(.batteryOnAC)
        case .charging, .onBattery:
            var parts: [String] = []
            if let watts, watts.isFinite, watts >= 0 {
                parts.append(String(format: "%.0f W", watts))
            }
            if let minutesRemaining, minutesRemaining > 0 {
                parts.append(l10n.f(isCharging ? .batteryTimeToFull : .batteryTimeLeft, minutesRemaining))
            }
            return parts.isEmpty ? l10n.t(.unavailable) : parts.joined(separator: " · ")
        }
    }
}

/// 表盘和点阵共用的只读状态图标。深色圆底让半满及低电量时的图标仍清晰可见。
struct BatteryStatusBadge: View {
    let status: BatteryStatus
    let l10n: L10nTable
    let bodyHeight: CGFloat

    var body: some View {
        // 随外壳等比缩放，保留上下两端电量条，尤其是中间两格的部分填充。
        let diameter = bodyHeight * 0.56
        let label = Text(l10n.t(status.title))
        Image(systemName: status.symbol)
            .resizable()
            .scaledToFit()
            .symbolRenderingMode(status == .full ? .palette : .monochrome)
            .fontWeight(status == .full ? .regular : .semibold)
            .foregroundStyle(status == .full ? Color.mint : .white, .white)
            .frame(width: diameter * 0.66, height: diameter * 0.55)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(Color(red: 0.055, green: 0.09, blue: 0.15)))
            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: max(0.7, diameter * 0.024)))
            .accessibilityLabel(label)
            .help(label)
    }
}
