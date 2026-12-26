import AppKit
import Testing
@testable import bardesk

@Suite("全部屏幕与每屏配置")
@MainActor
struct AllDisplaysBindingTests {
    private let suite = "bardesk.tests.all-displays.\(UUID())"

    @Test("默认单屏，全选后保存并锁定原画布，重启后改选同一屏也能退出全选")
    func selectionAndCanvasPersist() throws {
        let screen = try #require(NSScreen.screens.first)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func open() -> DisplayBinder {
            DisplayBinder(store: DisplayProfileStore(defaults: defaults), screenProvider: { [screen] },
                          observeSystemChanges: false)
        }
        let binder = open()
        #expect(!binder.allDisplays)
        binder.selectForEditing(screen)
        #expect(!binder.allDisplays && binder.target?.displayID == screen.displayID)
        binder.unlockedDisplayID = screen.displayID
        let edited = NSRect(x: screen.frame.minX + 22, y: screen.frame.minY + 14, width: 420, height: 160)
        binder.editedWindowFrame = { _ in edited }
        #expect(binder.bindAll())
        #expect(binder.allDisplays && binder.unlockedDisplayID == nil)
        #expect(binder.target?.displayID == screen.displayID)
        let canvas = DisplayProfileStore(defaults: defaults).profile(for: screen.displayID).canvas
        #expect(canvas == CanvasConfig.capture(windowFrame: edited, screenFrame: screen.frame, previous: .init()))

        binder.selectForEditing(screen)
        #expect(binder.allDisplays)
        let reopened = open()
        #expect(reopened.bindInitial())
        #expect(reopened.allDisplays && reopened.target?.displayID == screen.displayID)
        reopened.bind(to: screen)
        #expect(!reopened.allDisplays)
        let single = open()
        #expect(single.bindInitial())
        #expect(!single.allDisplays && single.target?.displayID == screen.displayID)
    }

    @Test("全选可以从零屏启动，暂时无屏仍记住选择，显示前重新读取清单")
    func emptyInventoryAndShow() throws {
        let screen = try #require(NSScreen.screens.first)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var screens: [NSScreen] = []
        let first = DisplayBinder(store: DisplayProfileStore(defaults: defaults), screenProvider: { screens },
                                  observeSystemChanges: false)
        #expect(!first.bindAll())
        #expect(first.allDisplays && first.hasRememberedSelection)
        let binder = DisplayBinder(store: DisplayProfileStore(defaults: defaults), screenProvider: { screens },
                                   observeSystemChanges: false)
        #expect(!binder.bindInitial())
        #expect(binder.allDisplays && !binder.canShow)
        screens = [screen]
        binder.rebind()
        #expect(binder.target?.displayID == screen.displayID)
        screens = []
        // 在系统断屏通知前，设置页可能还保留着过时的选项。
        binder.selectForEditing(screen)
        #expect(binder.allDisplays && binder.target == nil && !binder.prepareForShow())
        screens = [screen]
        #expect(binder.prepareForShow())
        #expect(binder.allDisplays && binder.target?.displayID == screen.displayID)
    }

    @Test("全选的编辑屏不在时立即改用首屏，不复制布局。临时调试只在当前进程改为单屏")
    func missingAnchorAndTransientSelection() throws {
        let screen = try #require(NSScreen.screens.first)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        let absent = screen.displayID &+ 1000
        store.remember(.init(displayID: absent, uuid: "absent"))
        var original = DisplayProfile()
        original.skin = .matrix
        store.save(original, for: absent)
        let first = DisplayBinder(store: store, screenProvider: { [] }, observeSystemChanges: false)
        first.bindAll()
        let saved = store.boundIdentity
        let debug = DisplayBinder(store: store, screenProvider: { [screen] }, observeSystemChanges: false)
        debug.bind(to: screen, persist: false)
        #expect(debug.prepareForShow())
        #expect(!debug.allDisplays && store.boundIdentity == saved)

        let reopened = DisplayProfileStore(defaults: defaults)
        let binder = DisplayBinder(store: reopened, screenProvider: { [screen] }, observeSystemChanges: false)
        #expect(binder.bindInitial())
        #expect(binder.allDisplays && binder.target?.displayID == screen.displayID)
        #expect(reopened.boundIdentity == screen.selectionIdentity)
        #expect(reopened.profile(for: screen.displayID) == DisplayProfile())
        #expect(reopened.profile(for: absent) == original)
    }

    @Test("编辑屏不随列表顺序改变，副屏换号后读写仍归原屏，旧编号可被新屏复用")
    func secondaryIdentityAndFallback() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        let anchor = DisplaySelectionIdentity(displayID: 10, uuid: "A")
        let secondary = DisplaySelectionIdentity(displayID: 20, uuid: "B")
        let replacement = DisplaySelectionIdentity(displayID: 20, uuid: "C")
        let moved = DisplaySelectionIdentity(displayID: 30, uuid: "B")
        store.remember(.init(displayID: 20, uuid: "previous-owner"))
        var previous = DisplayProfile()
        previous.scale = 0.75
        store.save(previous, for: 20)
        store.remember(anchor)
        DisplayBinder(store: store, screenProvider: { [] }, observeSystemChanges: false).bindAll()
        #expect(store.resolveSelection(in: [secondary, anchor]) == anchor)
        #expect(store.profile(for: 20) == DisplayProfile())
        var profile = DisplayProfile()
        profile.scale = 1.5
        store.save(profile, for: 20)
        #expect(store.resolveSelection(in: [anchor, replacement, moved]) == anchor)
        #expect(store.profile(for: 30) == profile)
        #expect(store.profile(for: 20) == DisplayProfile())
        #expect(store.profile(for: 10) == DisplayProfile())
        var other = DisplayProfile()
        other.skin = .matrix
        store.save(other, for: 20)
        #expect(store.resolveSelection(in: [moved, replacement]) == moved)
        store.remember(moved)
        let reopened = DisplayProfileStore(defaults: defaults)
        #expect(reopened.resolveSelection(in: [anchor, replacement, moved]) == moved)
        #expect(reopened.profile(for: 20) == other)
        #expect(reopened.profile(for: 30) == profile)
        let restored = DisplaySelectionIdentity(displayID: 40, uuid: "previous-owner")
        #expect(reopened.resolveSelection(in: [moved, restored]) == moved)
        #expect(reopened.profile(for: 40) == previous)
    }

    @Test("副屏安全迁移旧数字档后发现 UUID 冲突，另一台同型号屏不能继承其布局或额度")
    func secondaryLegacyMigrationAndDuplicateUUID() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        let anchor = DisplaySelectionIdentity(displayID: 10, uuid: "A")
        let secondary = DisplaySelectionIdentity(displayID: 20, uuid: "B")
        let duplicate = DisplaySelectionIdentity(displayID: 30, uuid: "B")
        var legacy = DisplayProfile()
        legacy.skin = .matrix
        legacy.enabledWidgets = [.clock, .aiQuota]
        store.save(legacy, for: 20)
        store.remember(anchor)
        DisplayBinder(store: store, screenProvider: { [] }, observeSystemChanges: false).bindAll()
        #expect(store.resolveSelection(in: [anchor, secondary]) == anchor)
        #expect(store.profile(for: 20).enabledWidgets == [.clock])
        let reopened = DisplayProfileStore(defaults: defaults)
        #expect(reopened.resolveSelection(in: [anchor, duplicate, secondary]) == anchor)
        #expect(reopened.profile(for: 20).skin == .matrix)
        #expect(reopened.profile(for: 30) == DisplayProfile())
        #expect(reopened.boundIdentity == anchor)
    }
}
