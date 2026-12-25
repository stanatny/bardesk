import AppKit
import IOKit.ps
import Testing
@testable import bardesk

@Suite("电池状态和电量")
struct BatteryStatusTests {
    @Test("预览的四种供电状态与实际状态推导一致")
    func previewStates() {
        let states: [String: BatteryStatus] = ["pluggedIn": .pluggedIn, "charging": .charging,
                                               "onBattery": .onBattery, "full": .full]
        for (name, status) in states {
            let env = ["BARDESK_PREVIEW_POWER": name]
            #expect(PreviewData.snapshot(environment: env).battery.status == status)
            #expect(PreviewData.snapshot(hasBattery: false, environment: env).battery.status == .noBattery)
        }
    }

    private let zh = L10nTable(lang: .zhHans)
    private let en = L10nTable(lang: .en)

    @MainActor
    @Test("四种电池状态使用不同的系统图标，移除易混淆的对勾")
    func distinctStatusSymbols() {
        let states: [BatteryStatus] = [.charging, .pluggedIn, .onBattery, .full]
        #expect(Set(states.map(\.symbol)).count == states.count)
        for state in states + [.noBattery, .unknown] {
            #expect(!state.symbol.contains("checkmark"))
            #expect(NSImage(systemSymbolName: state.symbol, accessibilityDescription: nil) != nil)
        }
    }

    @Test("接电未充电时，即使系统标记已充满，也如实显示 80%", arguments: [false, true])
    func pluggedInAtEighty(full: Bool) {
        let battery = BatteryMetrics(isAvailable: true, hasBattery: true, percent: 80, isOnAC: true, isFull: full)
        #expect(battery.status == .pluggedIn)
        #expect(battery.displayedPercent == 80)
        #expect(battery.status.symbol == "powerplug.fill")
        #expect(zh.t(battery.status.title) == "已接电源")
        #expect(battery.caption(zh) == "未充电")
        #expect(en.t(battery.status.title) == "Plugged in")
        #expect(battery.caption(en) == "Not charging")
        #expect(BatteryLevelCells.split(percent: battery.percent) == (8, 0))
    }

    @Test("满电需同时确认接电、停止充电、100% 和充满标记")
    func fullRequiresAgreement() {
        var battery = BatteryMetrics(isAvailable: true, hasBattery: true, percent: 100, isOnAC: true)
        #expect(battery.status == .pluggedIn)
        battery.isFull = true
        #expect(battery.status == .full)
        #expect(zh.t(battery.status.title) == "已充满")
        battery.isCharging = true
        #expect(battery.status == .charging)
        battery.isCharging = false
        battery.isOnAC = false
        #expect(battery.status == .onBattery)
        let nearlyFull = BatteryProvider.reading(from: [
            kIOPSMaxCapacityKey: 1000,
            kIOPSCurrentCapacityKey: 999,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue,
            kIOPSIsChargingKey: false,
            kIOPSIsChargedKey: true,
        ])
        #expect(nearlyFull.displayedPercent == 99)
        #expect(nearlyFull.status == .pluggedIn)
    }

    @Test("充放电分别取距充满时间与可用时间，放电瓦数无加号")
    func chargeAndDischarge() {
        var source: [String: Any] = [
            kIOPSMaxCapacityKey: 200,
            kIOPSCurrentCapacityKey: 168,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue,
            kIOPSIsChargingKey: true,
            kIOPSTimeToFullChargeKey: 38,
            kIOPSTimeToEmptyKey: 92,
        ]
        var battery = BatteryProvider.reading(from: source)
        battery.watts = 42
        #expect(battery.displayedPercent == 84)
        #expect(battery.status == .charging)
        #expect(battery.status.symbol == "bolt.fill")
        #expect(battery.caption(zh) == "42 W · 约 38 分钟充满")
        source[kIOPSIsChargingKey] = false
        source[kIOPSPowerSourceStateKey] = kIOPSBatteryPowerValue
        battery = BatteryProvider.reading(from: source)
        battery.watts = 12
        #expect(battery.status == .onBattery)
        #expect(battery.caption(en) == "12 W · 92 min left")
        source[kIOPSTimeToEmptyKey] = -1
        battery = BatteryProvider.reading(from: source)
        #expect(battery.minutesRemaining == nil)
        #expect(battery.caption(zh) == zh.t(.unavailable))
    }

    @Test("区分未探测、无内置电池、丢失数据和真实零电量")
    func missingData() {
        #expect(BatteryMetrics().status == .unknown)
        let desktop = BatteryMetrics(isAvailable: true, isOnAC: true)
        #expect(desktop.status == .noBattery)
        #expect(desktop.displayedPercent == nil)
        #expect(desktop.caption(zh) == "外接电源 · 无内置电池")
        var source: [String: Any] = [
            kIOPSMaxCapacityKey: 100,
            kIOPSCurrentCapacityKey: 0,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue,
            kIOPSIsChargingKey: false,
        ]
        #expect(BatteryProvider.reading(from: source).displayedPercent == 0)
        for key in source.keys {
            var incomplete = source
            incomplete.removeValue(forKey: key)
            let reading = BatteryProvider.reading(from: incomplete)
            #expect(reading.status == .unknown)
            #expect(reading.displayedPercent == nil)
        }
        source[kIOPSMaxCapacityKey] = 0
        #expect(BatteryProvider.reading(from: source).status == .unknown)
    }
}
