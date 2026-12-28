import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("离席布局与日常配置")
struct AwayStoreTests {
    private let a = DisplaySelectionIdentity(displayID: 1, uuid: "display-A")
    private let b = DisplaySelectionIdentity(displayID: 2, uuid: "display-B")

    private func withStore(_ body: (UserDefaults, DisplayProfileStore, AwayStore) throws -> Void) throws {
        let suite = "bardesk.tests.away.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let daily = DisplayProfileStore(defaults: defaults)
        try body(defaults, daily, AwayStore(defaults: defaults, profileStore: daily))
    }

    private func screens(_ ids: DisplaySelectionIdentity...) -> [DashboardDisplay] {
        ids.map { DashboardDisplay(identity: $0, frame: .zero) }
    }

    @Test("日常布局不带入离席，交换系统编号和重启后按屏恢复")
    func separateModes() throws {
        try withStore { defaults, daily, away in
            daily.remember(a)
            var normal = DisplayProfile()
            normal.selectDynamicWallpaper(.mist)
            normal.canvas.width = 1430
            normal.enableWidget(.gpu, layout: .compact)
            daily.save(normal, for: 1)
            away.reconcile(screens(a, b))
            var clock = away.configuration(for: a)
            #expect(clock.mode == .background)
            #expect(clock.profile.wallpaperKind == .still)
            #expect(clock.profile.background == BackgroundTheme.blueHour.rawValue)
            #expect(clock.profile.orderedWidgets(layout: .regular).isEmpty)
            clock.mode = .clock
            clock.showSeconds = true
            clock.showDate = true
            away.save(clock, for: a)
            var strip = away.configuration(for: b)
            strip.mode = .widgets
            strip.profile.enableWidget(.battery, layout: .compact)
            strip.profile.enableWidget(.cpu, layout: .compact)
            strip.profile.swapWidgets(0, 1, layout: .compact)
            strip.profile.widgetSpans[.cpu] = 2
            away.save(strip, for: b)
            #expect(daily.profile(for: 1) == normal)
            #expect(daily.boundIdentity == a)
            #expect(defaults.data(forKey: "display.profile.display-B") == nil)

            let next = AwayStore(defaults: defaults)
            let newA = DisplaySelectionIdentity(displayID: b.displayID, uuid: a.uuid)
            let newB = DisplaySelectionIdentity(displayID: a.displayID, uuid: b.uuid)
            next.reconcile(screens(newB, newA))
            #expect(next.configuration(for: newA) == clock)
            #expect(next.configuration(for: newB) == strip)
            #expect(next.profile(for: newB).effectiveWidgets(layout: .compact, hasBattery: false) == [.battery, .cpu])
            #expect(next.profile(for: newB).widgetSpans[.cpu] == 2)
        }
    }

    @Test("来源、连接和刷新间隔即时共用。离席保存和隐藏不会覆盖新清单或撤销账号")
    func sharedQuota() throws {
        try withStore { defaults, daily, away in
            daily.remember(a)
            let connections = daily.quotaConnections
            connections.connect(.codex)
            connections.connect(.kimi)
            var prefs = QuotaPreferences(sources: [.codex, .kimi], refreshMinutes: 5)
            connections.saveSelection(prefs)
            var normal = DisplayProfile()
            normal.enableWidget(.aiQuota, layout: .compact)
            daily.save(normal, for: 1)

            var value = away.configuration(for: b)
            value.mode = .widgets
            value.profile.enableWidget(.aiQuota, layout: .regular)
            value.profile.widgetSpans[.aiQuota] = 1
            away.save(value, for: b)
            value = away.configuration(for: b)
            #expect(value.profile.quota.sources == [.codex, .kimi])
            #expect(value.profile.quota.refreshMinutes == 5)
            #expect(value.profile.quota.access(.codex) == .direct)
            prefs.sources.reverse()
            prefs.periods[.kimi] = .monthly
            prefs.refreshMinutes = 30
            connections.saveSelection(prefs)
            value.profile.quota.stackedPeriods = true
            value.profile.quota.hideMoney = true
            away.save(value, for: b)
            let quota = away.profile(for: b).quota
            #expect(quota.refreshMinutes == 30 && quota.sources == [.kimi, .codex])
            #expect(quota.periods[.kimi] == .monthly && quota.stackedPeriods && quota.hideMoney)
            #expect(!daily.profile(for: 1).quota.stackedPeriods)
            let data = try #require(defaults.data(forKey: "away.settings.v1"))
            let json = String(decoding: data, as: UTF8.self)
            #expect(!json.contains("codex") && !json.contains("kimi") && !json.contains("connections"))
            connections.forget(.kimi)
            #expect(away.profile(for: b).quota.access(.kimi) == .unconfigured)
            value.mode = .background
            away.save(value, for: b)
            #expect(away.profile(for: b).quota.sources.isEmpty)
            #expect(away.profile(for: b).orderedWidgets(layout: .regular).isEmpty)
            #expect(away.configuration(for: b).profile.enabledWidgets == [.aiQuota])
            value.mode = .widgets
            value.profile.disableWidget(.aiQuota, layout: .regular)
            away.save(value, for: b)
            #expect(away.profile(for: b).quota.sources.isEmpty)
            var restored = away.configuration(for: b)
            restored.profile.enableWidget(.aiQuota, layout: .regular)
            away.save(restored, for: b)
            #expect(away.profile(for: b).quota.hideMoney && away.profile(for: b).quota.stackedPeriods)
            #expect(daily.profile(for: 1).enabledWidgets.contains(.aiQuota))
            #expect(daily.profile(for: 1).quota.access(.codex) == .direct)
            #expect(connections.saved.sources == [.kimi, .codex])
        }
    }

    @Test("局部背景仅影响目标。统一更换覆盖离线屏和新屏，但保留时钟和其他屏幕的组件")
    func wallpaperScope() throws {
        try withStore { defaults, _, away in
            away.reconcile(screens(a, b))
            var value = away.configuration(for: a)
            value.mode = .clock
            value.showDate = true
            away.save(value, for: a)
            var strip = away.configuration(for: b)
            strip.mode = .widgets
            strip.profile.enabledWidgets = [.cpu, .memory]
            away.save(strip, for: b)
            var background = DisplayProfile()
            background.selectStillWallpaper(.customImage)
            background.customImage = CustomImageSource(bookmark: Data([1, 2]), fileName: "test.jpg")
            background.enabledWidgets = [.network]
            away.applyBackground(background, to: b)
            #expect(away.configuration(for: a) == value)
            let restored = AwayStore(defaults: defaults)
            #expect(restored.profile(for: b).customImage == background.customImage)
            #expect(restored.profile(for: b).enabledWidgets == [.cpu, .memory])

            away.reconcile(screens(a))
            background.selectDynamicWallpaper(.mist)
            background.backgroundDimming = 1.25
            away.applyBackground(background, to: nil)
            let c = DisplaySelectionIdentity(displayID: 3, uuid: "display-C")
            let next = AwayStore(defaults: defaults)
            next.reconcile(screens(c, a, b))
            for id in [a, b, c] {
                let profile = next.profile(for: id)
                #expect(profile.wallpaperKind == .dynamic && profile.dynamicWallpaper == .mist)
                #expect(profile.backgroundDimming == 1.25)
            }
            #expect(next.configuration(for: a).showDate && next.configuration(for: a).mode == .clock)
            #expect(next.profile(for: b).enabledWidgets == [.cpu, .memory])
            #expect(next.configuration(for: c).mode == .background)
            background.backgroundMotion = .video
            background.videoSource = VideoBackdropSource(bookmark: Data([3]), fileName: "test.mp4")
            next.applyBackground(background, to: nil)
            let finalProfile = AwayStore(defaults: defaults).profile(for: b)
            #expect(finalProfile.usesVideoWallpaper && finalProfile.videoSource == background.videoSource)
        }
    }

    @Test("旧离席档缺少轮播字段时，两类轮播均关闭，保留统一背景和单屏覆盖")
    func oldWallpaperWithoutRotation() throws {
        try withStore { defaults, _, _ in
            let old = """
            {
              "wallpaper": {
                "background":"pine-inlet", "wallpaperKind":"still", "dynamicWallpaper":"dynamic-aurora",
                "backgroundMotion":"still", "backgroundDimming":0.75, "motionSpeed":1
              },
              "layouts": {
                "display-B": {
                  "mode":"clock", "showDate":true, "showSeconds":false, "skin":"dial",
                  "widgets":[], "order":[], "forced":[], "spans":{}, "stackedPeriods":false,
                  "wallpaper": {
                    "background":"blue-hour", "wallpaperKind":"dynamic", "dynamicWallpaper":"dynamic-koi",
                    "backgroundMotion":"subtle", "backgroundDimming":1, "motionSpeed":1.5
                  }
                }
              },
              "ambiguous":[]
            }
            """
            defaults.set(Data(old.utf8), forKey: "away.settings.v1")
            let restored = AwayStore(defaults: defaults)
            #expect(restored.usesSharedWallpaper(for: a))
            #expect(!restored.usesSharedWallpaper(for: b))
            #expect(restored.profile(for: a).activeWallpaperID == "pine-inlet")
            #expect(restored.profile(for: a).backgroundDimming == 0.75)
            #expect(restored.profile(for: b).activeWallpaperID == "dynamic-koi")
            #expect(restored.profile(for: b).motionSpeed == 1.5)
            #expect(restored.configuration(for: b).mode == .clock && restored.configuration(for: b).showDate)
            for id in [a, b] {
                #expect(restored.profile(for: id).slideshow == SlideshowConfig())
                #expect(restored.profile(for: id).dynamicSlideshow == SlideshowConfig())
            }
        }
    }

    @Test("离席静态和动态范围独立保存，单屏改间隔即可单独轮播，布局和日常壁纸不受影响")
    func rotationScopes() throws {
        try withStore { defaults, daily, away in
            daily.remember(a)
            var normal = DisplayProfile()
            normal.selectDynamicWallpaper(.ocean)
            normal.dynamicSlideshow = SlideshowConfig(interval: .hourly, themes: ["dynamic-ocean", "dynamic-drive"])
            daily.save(normal, for: 1)

            let transient = DisplaySelectionIdentity(displayID: 3, uuid: nil)
            away.reconcile(screens(a, b, transient))
            var shared = away.profile(for: a)
            shared.slideshow = SlideshowConfig(interval: .custom, themes: ["blue-hour", "tea-terraces"],
                                               order: .shuffle, customSeconds: 40, transitionSeconds: 2.5)
            shared.dynamicSlideshow = SlideshowConfig(interval: .onWake, themes: ["dynamic-ocean", "dynamic-mist"],
                                                      order: .shuffle)
            away.applyBackground(shared, to: nil)
            var clock = away.configuration(for: a)
            clock.mode = .clock
            away.save(clock, for: a)
            #expect(away.usesSharedWallpaper(for: a) && away.usesSharedWallpaper(for: b))
            #expect(!away.hasWallpaperOverrides)

            var different = shared
            different.slideshow.customSeconds = 73
            away.applyBackground(different, to: b)
            away.applyBackground(different, to: transient)
            #expect(!away.usesSharedWallpaper(for: b) && !away.usesSharedWallpaper(for: transient))
            away.reconcile(screens(a, b))
            away.reconcile(screens(a, b, transient))
            #expect(away.usesSharedWallpaper(for: transient))
            let restored = AwayStore(defaults: defaults)
            restored.reconcile(screens(a))
            #expect(restored.hasWallpaperOverrides)
            #expect(restored.usesSharedWallpaper(for: a) && !restored.usesSharedWallpaper(for: b))
            restored.reconcile(screens(a, b))
            #expect(restored.profile(for: a).slideshow == shared.slideshow)
            #expect(restored.profile(for: b).slideshow == different.slideshow)
            #expect(restored.profile(for: b).dynamicSlideshow == shared.dynamicSlideshow)
            restored.applyBackground(shared, to: b)
            #expect(restored.usesSharedWallpaper(for: b))
            #expect(!restored.hasWallpaperOverrides)
            restored.applyBackground(different, to: b)

            shared.toggleAutoSwitch(.dynamic)
            restored.applyBackground(shared, to: nil)
            let next = AwayStore(defaults: defaults)
            for id in [a, b, transient] {
                let profile = next.profile(for: id)
                #expect(next.usesSharedWallpaper(for: id))
                #expect(profile.isAutoSwitching(.dynamic) && !profile.isAutoSwitching(.still))
                #expect(profile.dynamicSlideshow == shared.dynamicSlideshow)
                #expect(profile.slideshow == shared.slideshow)
                #expect(shared.dynamicSlideshow.themes.contains(profile.activeWallpaperID))
            }
            #expect(next.configuration(for: a).mode == .clock)
            #expect(daily.profile(for: 1) == normal)
        }
    }

    @Test("轮播范围按类别过滤，损坏的非空子集不能扩大到全部图库")
    func rotationCatalog() throws {
        try withStore { defaults, _, away in
            var profile = away.profile(for: a)
            profile.slideshow = SlideshowConfig(interval: .minutes30,
                                                themes: ["solid", "custom-image", "dynamic-ocean", "missing"])
            profile.dynamicSlideshow = SlideshowConfig(interval: .custom,
                                                       themes: ["dynamic-orbs", "nebula", "dynamic-corona", "dynamic-koi"])
            away.applyBackground(profile, to: nil)
            let loaded = AwayStore(defaults: defaults).profile(for: a)
            #expect(BackgroundPolicy.wallpaperIDs(kind: .still, selected: loaded.slideshow.themes).isEmpty)
            #expect(BackgroundPolicy.wallpaperIDs(kind: .dynamic, selected: loaded.dynamicSlideshow.themes)
                == ["dynamic-corona", "dynamic-koi"])
        }
    }

    @Test("重复 UUID 和无 UUID 只保留当前连接的选择，断开或重启后不把内容分给编号相同的另一块屏")
    func uncertainIdentities() throws {
        try withStore { defaults, _, away in
            let twin = DisplaySelectionIdentity(displayID: 4, uuid: a.uuid)
            let missing = DisplaySelectionIdentity(displayID: 5, uuid: nil)
            var value = AwayConfiguration()
            value.mode = .widgets
            value.profile.enabledWidgets = [.cpu, .aiQuota]
            away.reconcile(screens(a))
            away.save(value, for: a)
            away.reconcile(screens(a, twin, missing))
            for id in [a, twin, missing] { #expect(away.configuration(for: id).mode == .background) }
            away.save(value, for: twin)
            away.save(value, for: missing)
            #expect(away.configuration(for: twin).mode == .widgets)
            #expect(away.configuration(for: missing).mode == .widgets)
            #expect(away.configuration(for: a).mode == .background)
            away.reconcile([])
            away.save(value, for: twin)
            away.reconcile(screens(twin, missing))
            #expect(away.configuration(for: twin).mode == .background)
            #expect(away.configuration(for: missing).mode == .background)
            let next = AwayStore(defaults: defaults)
            next.reconcile(screens(a))
            #expect(next.configuration(for: a).mode == .background)
            next.save(value, for: a)
            #expect(AwayStore(defaults: defaults).configuration(for: a).mode == .background)
        }
    }
}
