import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("离席编辑器草稿")
struct AwayEditorTests {
    @Test("添加、移除、拖动和两格宽度只影响草稿，清空后仅显示背景")
    func widgets() throws {
        let suite = "bardesk.tests.away.edit.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        var initial = AwayConfiguration()
        initial.mode = .clock
        initial.showDate = true
        let draft = AwayWidgetDraft(initial, size: CGSize(width: 1920, height: 480), connections: store.quotaConnections)
        for item in WidgetRegistry.all { draft.add(item.id) }
        draft.add(.battery)
        #expect(draft.result.profile.enabledWidgets == WidgetRegistry.all.map(\.id))
        #expect(draft.result.profile.forcedWidgets.contains(.battery))
        #expect(draft.result.mode == .widgets)
        draft.value.profile.widgetSpans[.aiQuota] = 2
        draft.move(from: IndexSet(integer: WidgetRegistry.all.count - 1), to: 0)
        #expect(draft.result.profile.enabledWidgets.first == .aiQuota)
        #expect(draft.result.profile.widgetSpans[.aiQuota] == 2)
        #expect(initial.mode == .clock)
        #expect(initial.profile.enabledWidgets.isEmpty)
        for item in WidgetRegistry.all { draft.remove(item.id) }
        #expect(draft.result.mode == .background)
        #expect(draft.result.profile.widgetSpans.isEmpty)
        #expect(draft.result.profile.forcedWidgets.isEmpty)
        #expect(draft.result.showDate)
    }

    @Test("共用设置保存来源后立即可选，移除卡片不清空连接，也不改日常布局")
    func sharedQuota() throws {
        let suite = "bardesk.tests.away.edit.quota.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        let daily = DisplaySelectionIdentity(displayID: 88, uuid: "daily")
        store.remember(daily)
        var profile = DisplayProfile()
        profile.customLayout = true
        profile.enabledWidgets = [.network]
        store.save(profile, for: 88)
        let draft = AwayWidgetDraft(AwayConfiguration(), size: CGSize(width: 1440, height: 900),
                                    connections: store.quotaConnections)
        draft.add(.aiQuota)
        draft.value.profile.quota.hideMoney = true
        let shared = QuotaDraft(identity: .init(displayID: nil, uuid: nil), profile: DisplayProfile(), store: store)
        for source in [QuotaSource.codex, .kimi] {
            shared.select(source, enabled: true)
            shared.connected(source, via: .direct)
        }
        shared.preferences.refreshMinutes = 5
        shared.saveSelection()
        draft.syncQuota()
        #expect(draft.result.profile.quota.sources == [.codex, .kimi])
        #expect(draft.result.profile.quota.hideMoney)
        #expect(draft.result.profile.quota.refreshMinutes == 5)
        draft.remove(.aiQuota)
        #expect(store.quotaConnections.saved.access(.codex) == .direct)
        #expect(store.profile(for: 88) == profile)
        shared.move(.kimi, by: -1)
        shared.saveSelection()
        draft.add(.aiQuota)
        #expect(draft.result.profile.quota.sources == [.kimi, .codex])
        #expect(draft.result.profile.quota.hideMoney)
    }

    @Test("离席壁纸复用图库，切换选择范围保留每块屏的布局")
    func backgrounds() {
        var current = AwayConfiguration()
        current.mode = .widgets
        current.profile.enabledWidgets = [.cpu, .aiQuota]
        current.profile.widgetSpans = [.cpu: 2]
        let draft = AwayBackgroundDraft(current.profile, all: false)
        #expect(draft.gallery.items == WallpaperItem.catalog(.still))
        draft.browse(.dynamic)
        #expect(draft.gallery.items == WallpaperItem.catalog(.dynamic))
        draft.choose(.dynamic(.mist))
        draft.profile.backgroundDimming = 1.4
        #expect(draft.preview(current, selected: false) == current)
        let selected = draft.preview(current, selected: true)
        #expect(selected.profile.dynamicWallpaper == .mist)
        #expect(selected.profile.wallpaperKind == .dynamic)
        #expect(selected.profile.backgroundDimming == 1.4)
        #expect(selected.profile.enabledWidgets == current.profile.enabledWidgets)
        #expect(selected.profile.widgetSpans == current.profile.widgetSpans)
        #expect(selected.mode == .widgets)
        #expect(current.profile.wallpaperKind == .still)
        draft.all = true
        #expect(draft.preview(current, selected: false) == selected)
        draft.browse(.still)
        draft.choose(.still(.pineInlet))
        #expect(draft.profile.background == BackgroundTheme.pineInlet.rawValue)
        #expect(draft.profile.wallpaperKind == .still)
        draft.browse(.dynamic)
        #expect(draft.profile.dynamicWallpaper == .mist)
    }

    @Test("两类离席轮播初始关闭，各自保留间隔、顺序、主题和静态过渡")
    func separateRotations() {
        let initial = AwayConfiguration()
        let draft = AwayBackgroundDraft(initial.profile, all: true)
        #expect(!draft.rotating)
        draft.setRotation(true)
        #expect(draft.profile.slideshow.interval == .minutes15)
        draft.setInterval(.custom)
        draft.secondsText = " 42 "
        draft.profile.activeSlideshow.order = .shuffle
        draft.profile.slideshow.transitionSeconds = 3.5
        draft.browse(.dynamic)
        #expect(!draft.rotating)
        #expect(draft.profile.slideshow.seconds == 42)
        draft.setRotation(true)
        draft.setInterval(.onWake)
        draft.beginSelection()
        draft.gallery.draft = []
        draft.choose(.dynamic(.mist))
        draft.choose(.dynamic(.prism))
        draft.finishSelection(save: true)
        #expect(draft.profile.dynamicSlideshow.themes == [DynamicWallpaper.mist.id, DynamicWallpaper.prism.id])
        #expect(draft.profile.dynamicWallpaper == .mist)
        draft.browse(.still)
        #expect(draft.rotating)
        #expect(draft.secondsText == "42")
        #expect(draft.profile.activeSlideshow.order == .shuffle)
        #expect(draft.profile.slideshow.transitionSeconds == 3.5)
        draft.setRotation(false)
        #expect(!draft.rotating)
        draft.setRotation(true)
        #expect(draft.profile.slideshow.interval == .custom)
        draft.browse(.dynamic)
        #expect(draft.profile.activeSlideshow.interval == .onWake)
        #expect(draft.profile.activeSlideshow.order == .sequential)
        #expect(draft.profile.dynamicSlideshow.themes.count == 2)
        #expect(initial.profile.slideshow.interval == .off)
        #expect(initial.profile.dynamicSlideshow.interval == .off)
    }

    @Test("跨页多选不提前生效，清空和单张均不得误存为全部，取消保留已选")
    func rotationSelection() throws {
        let draft = AwayBackgroundDraft(AwayConfiguration().profile, all: false)
        draft.setRotation(true)
        let previous = draft.profile
        draft.beginSelection()
        #expect(draft.gallery.draft?.count == draft.gallery.items.count)
        draft.gallery.draft = []
        draft.finishSelection(save: true)
        #expect(draft.editing)
        draft.gallery.selectPage(0)
        let first = try #require(draft.gallery.visible.first)
        draft.choose(first)
        draft.finishSelection(save: true)
        #expect(draft.editing)
        #expect(!draft.canFinishSelection)
        draft.gallery.selectPage(1)
        let second = try #require(draft.gallery.visible.first)
        draft.choose(second)
        #expect(draft.previewProfile.activeWallpaperID == second.id)
        #expect(draft.profile == previous)
        draft.browse(.dynamic)
        #expect(draft.gallery.kind == .still)
        draft.finishSelection(save: true)
        #expect(!draft.editing)
        #expect(draft.profile.slideshow.themes == [first.id, second.id])
        #expect(draft.profile.slideshow.themes.contains(draft.profile.background))
        #expect(draft.rotating)
        let selected = draft.profile
        draft.beginSelection()
        draft.gallery.edit(selection: [])
        draft.finishSelection(save: false)
        #expect(draft.profile == selected)
        draft.beginSelection()
        draft.gallery.edit(selection: [])
        draft.finishSelection(save: true)
        #expect(draft.profile.slideshow.themes.isEmpty)
        #expect(draft.rotating)
    }

    @Test("点击固定单张或导入本地媒体只暂停对应类型，恢复时回到内置图库")
    func fixedMedia() {
        var initial = AwayConfiguration().profile
        initial.slideshow = SlideshowConfig(interval: .hourly, order: .shuffle)
        initial.dynamicSlideshow = SlideshowConfig(interval: .minutes30, themes: [DynamicWallpaper.koi.id, DynamicWallpaper.drive.id])
        let draft = AwayBackgroundDraft(initial, all: true)
        draft.choose(.still(.pineInlet))
        #expect(!draft.rotating)
        #expect(draft.profile.dynamicSlideshow == initial.dynamicSlideshow)
        draft.setRotation(true)
        #expect(draft.profile.slideshow == initial.slideshow)
        let file = LocalFileReference(bookmark: Data([1]), fileName: "test")
        draft.useLocalFile(file, video: true)
        #expect(draft.profile.usesVideoWallpaper)
        #expect(draft.profile.dynamicSlideshow.interval == .off)
        #expect(draft.profile.slideshow == initial.slideshow)
        draft.setRotation(true)
        #expect(!draft.profile.usesVideoWallpaper)
        #expect(draft.profile.dynamicSlideshow == initial.dynamicSlideshow)
        #expect(draft.profile.dynamicSlideshow.themes.contains(draft.profile.dynamicWallpaper.id))
        draft.useLocalFile(file, video: false)
        #expect(draft.profile.background == BackgroundTheme.customImage.rawValue)
        #expect(draft.profile.slideshow.interval == .off)
        #expect(draft.profile.dynamicSlideshow == initial.dynamicSlideshow)
        draft.setRotation(true)
        #expect(draft.profile.slideshow == initial.slideshow)
        #expect(draft.gallery.items.map(\.id).contains(draft.profile.background))
        draft.browse(.dynamic)
        draft.choose(.dynamic(.beacon))
        #expect(!draft.rotating)
        #expect(draft.profile.dynamicWallpaper == .beacon)
        #expect(draft.profile.slideshow == initial.slideshow)
    }

    @Test("自定义间隔在离开当前分类、暂停或保存时提交，越界限幅，无效保留")
    func duration() {
        let draft = AwayBackgroundDraft(AwayConfiguration().profile, all: true)
        draft.setRotation(true)
        draft.setInterval(.custom)
        draft.secondsText = "9"
        draft.commitSeconds()
        #expect(draft.profile.slideshow.seconds == 10)
        draft.secondsText = "90000"
        draft.setRotation(false)
        #expect(draft.profile.slideshow.customSeconds == 86400)
        draft.setRotation(true)
        draft.secondsText = "not a duration"
        draft.browse(.dynamic)
        #expect(draft.profile.slideshow.seconds == 86400)
        draft.setRotation(true)
        draft.setInterval(.custom)
        draft.secondsText = "137"
        draft.setInterval(.hourly)
        #expect(draft.profile.dynamicSlideshow.customSeconds == 137)
        #expect(draft.profile.slideshow.seconds == 86400)
    }
}
