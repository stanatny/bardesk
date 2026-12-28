import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("离席背景同步与单屏例外")
struct AwayRotationTests {
    private let screens = (1...4).map {
        DashboardDisplay(identity: .init(displayID: UInt32($0), uuid: "away-\($0)"), frame: .zero)
    }

    private func exercise(_ body: (AwayStore, AwayRotation, () -> [BackgroundCarousel]) throws -> Void) throws {
        let domain = "bardesk.tests.away.rotation.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: domain))
        let store = AwayStore(defaults: defaults)
        var timers: [BackgroundCarousel] = []
        let rotation = AwayRotation {
            let timer = BackgroundCarousel()
            timers.append(timer)
            return timer
        }
        defer {
            rotation.stop()
            defaults.removePersistentDomain(forName: domain)
        }
        store.reconcile(screens)
        try body(store, rotation, { timers })
    }

    @Test("四屏共享一次随机抽取，重排、断开、重新加入不重置。回桌后丢弃轮播进度")
    func synchronized() throws {
        try exercise { store, player, timers in
            let ids = screens.map(\.identity)
            var profile = AwayConfiguration().profile
            profile.selectDynamicWallpaper(.mist)
            let list = [DynamicWallpaper.mist.id, DynamicWallpaper.koi.id, DynamicWallpaper.dune.id]
            profile.dynamicSlideshow = .init(interval: .minutes15, themes: list, order: .shuffle)
            store.applyBackground(profile, to: nil)
            var clock = store.configuration(for: ids[1])
            clock.mode = .clock
            store.save(clock, for: ids[1])
            let revision = store.revision
            player.reconcile(screens, store: store)
            let timer = try #require(timers().first)
            timer.onAdvance?("timer")
            let next = player.profile(for: ids[0], store: store).activeWallpaperID
            #expect(next != profile.activeWallpaperID)
            #expect(ids.allSatisfy { player.profile(for: $0, store: store).activeWallpaperID == next })
            player.reconcile(Array(screens.dropFirst()), store: store)
            player.reconcile(screens.reversed(), store: store)
            #expect(timers().count == 1)
            #expect(player.profile(for: ids[0], store: store).activeWallpaperID == next)
            timer.onAdvance?("timer")
            let last = player.profile(for: ids[1], store: store).activeWallpaperID
            #expect(Set([profile.activeWallpaperID, next, last]) == Set(list))
            #expect(store.revision == revision)
            #expect(store.configuration(for: ids[1]) == clock)
            player.stop()
            player.reconcile(screens, store: store)
            timer.onAdvance?("timer")
            #expect(timers().count == 2)
            #expect(player.profile(for: ids[0], store: store).dynamicWallpaper == .mist)
        }
    }

    @Test("静态组只换选中的壁纸，独立动态组单独切换，固定屏不动，断屏后旧回调失效")
    func independent() throws {
        try exercise { store, player, timers in
            let ids = screens.map(\.identity)
            var profile = AwayConfiguration().profile
            profile.slideshow = .init(interval: .minutes15, themes: [BackgroundTheme.blueHour.id, BackgroundTheme.teaTerraces.id])
            store.applyBackground(profile, to: nil)
            player.reconcile(screens, store: store)
            let base = try #require(timers().first)
            profile.selectStillWallpaper(.redCanyon)
            store.applyBackground(profile, to: ids[2])
            profile.selectDynamicWallpaper(.mist)
            profile.dynamicSlideshow = .init(interval: .hourly, themes: [DynamicWallpaper.mist.id, DynamicWallpaper.koi.id])
            store.applyBackground(profile, to: ids[3])
            player.reconcile(screens, store: store)
            try #require(timers().count == 2)
            base.onAdvance?("timer")
            let after = ids.map { player.profile(for: $0, store: store).activeWallpaperID }
            #expect(after == ["tea-terraces", "tea-terraces", "red-canyon", "dynamic-mist"])
            timers()[1].onAdvance?("timer")
            #expect(player.profile(for: ids[3], store: store).dynamicWallpaper == .koi)
            player.reconcile([], store: store)
            base.onAdvance?("timer")
            #expect(player.profile(for: ids[0], store: store).background == "blue-hour")
        }
    }

    @Test("暂停时不换图，恢复时只处理一次挂起的唤醒；固定图和本地视频不启动调度")
    func suspended() throws {
        try exercise { store, player, timers in
            let id = screens[0].identity
            player.reconcile(screens, store: store)
            var profile = AwayConfiguration().profile
            profile.wallpaperKind = .dynamic
            profile.backgroundMotion = .video
            profile.dynamicSlideshow = .init(interval: .onWake)
            store.applyBackground(profile, to: nil)
            player.reconcile(screens, store: store)
            #expect(timers().isEmpty)
            profile.backgroundMotion = .subtle
            profile.dynamicWallpaper = .aurora
            store.applyBackground(profile, to: nil)
            player.reconcile(screens, store: store)
            let timer = try #require(timers().first)
            player.setPaused(true)
            timer.onAdvance?("wake")
            timer.onAdvance?("wake")
            #expect(player.profile(for: id, store: store).dynamicWallpaper == .aurora)
            player.setPaused(false)
            #expect(player.profile(for: id, store: store).dynamicWallpaper == .cosmos)
        }
    }
}
