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
}
