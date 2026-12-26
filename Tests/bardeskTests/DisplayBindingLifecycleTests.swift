import AppKit
import Combine
import Testing
@testable import bardesk

@Suite("目标屏拔插与绑定记忆")
@MainActor
struct DisplayBindingLifecycleTests {
    private func makeStore() throws -> (String, UserDefaults, DisplayProfileStore) {
        let suite = "bardesk.tests.binding.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (suite, defaults, DisplayProfileStore(defaults: defaults))
    }

    @Test("屏幕从列表消失时立即清空目标，保留记忆而不等待旧宽限计时")
    func missingDisplayClearsTargetImmediately() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        var screens = [screen]
        let binder = DisplayBinder(store: store, screenProvider: { screens }, observeSystemChanges: false)
        binder.bind(to: screen)
        let identity = store.boundIdentity
        #expect(binder.target?.displayID == screen.displayID)

        screens = []
        binder.rebind()
        #expect(binder.target == nil)
        #expect(store.boundIdentity == identity)
        #expect(binder.hasRememberedSelection)

        screens = [screen]
        binder.rebind()
        #expect(binder.target?.displayID == screen.displayID)
        #expect(store.boundIdentity == identity)
    }

    @Test("首次没有记录与记住的屏缺席是不同状态，不替用户选择其他屏")
    func rememberedMissingDisplayIsNotFirstLaunch() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let binder = DisplayBinder(store: store, screenProvider: { [screen] }, observeSystemChanges: false)
        #expect(!binder.hasRememberedSelection)
        #expect(!binder.bindInitial())
        #expect(binder.target == nil)
        store.boundDisplayID = screen.displayID &+ 1000
        store.boundUUID = "missing-screen"
        #expect(binder.hasRememberedSelection)
        #expect(!binder.bindInitial())
        #expect(binder.target == nil)
        #expect(store.boundUUID == "missing-screen")
    }

    @Test("旧记录只有名称与尺寸匹配时不猜另一块屏；数字 ID 确认后补齐 UUID")
    func legacyIdentityDoesNotGuessByNameAndSize() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.boundDisplayID = screen.displayID &+ 1000
        store.boundName = screen.localizedName
        store.boundSize = screen.frame.size
        #expect(store.resolveBound(in: [screen]) == nil)
        #expect(store.boundDisplayID == screen.displayID &+ 1000)
        store.boundDisplayID = screen.displayID
        let binder = DisplayBinder(store: store, screenProvider: { [screen] }, observeSystemChanges: false)
        #expect(binder.bindInitial())
        #expect(store.boundUUID == screen.displayUUID)
    }

    @Test("缺席期间明确选新屏会替换记忆，之后重解析不还原旧选择")
    func explicitSelectionReplacesMissingChoice() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.boundDisplayID = screen.displayID &+ 1000
        store.boundUUID = "old-missing-screen"
        let binder = DisplayBinder(store: store, screenProvider: { [screen] }, observeSystemChanges: false)
        #expect(!binder.bindInitial())
        binder.bind(to: screen)
        binder.rebind()
        #expect(store.boundDisplayID == screen.displayID)
        #expect(store.boundUUID == screen.displayUUID)
        #expect(binder.target?.displayID == screen.displayID)
    }

    @Test("调试临时绑定跨缺席和恢复仍保留，不写入或回退到用户保存的选择")
    func transientSelectionDoesNotRewriteSavedChoice() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.boundDisplayID = screen.displayID &+ 1000
        store.boundUUID = "persistent-choice"
        let original = store.boundIdentity
        var screens = [screen]
        let binder = DisplayBinder(store: store, screenProvider: { screens }, observeSystemChanges: false)
        binder.bind(to: screen, persist: false)
        binder.rebind()
        #expect(binder.target?.displayID == screen.displayID)
        screens = []
        binder.rebind()
        #expect(binder.target == nil)
        screens = [screen]
        binder.rebind()
        #expect(binder.target?.displayID == screen.displayID)
        #expect(store.boundIdentity == original)
    }

    @Test("数字 ID 往返并重启后恢复同一块屏最后修改的整套自定义设置")
    func latestCustomProfileSurvivesIDRoundTrip() throws {
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.boundDisplayID = 10
        store.boundUUID = "A"
        store.save(DisplayProfile(), for: 10)
        store.remember(.init(displayID: 20, uuid: "A"))
        var updated = DisplayProfile()
        updated.useCustomLayout(layout: .regular)
        updated.enabledWidgets = [.gpu, .clock, .battery]
        updated.forcedWidgets = [.battery]
        updated.widgetOrder = [.gpu, .network, .clock, .battery]
        updated.widgetSpans = [.gpu: 2]
        updated.gridColumns = 3
        updated.gridRows = 2
        updated.scale = 1.25
        updated.skin = .matrix
        updated.wallpaperKind = .still
        updated.background = "jade-mist"
        updated.canvas.mode = .custom
        updated.canvas.anchor = .bottomLeft
        updated.canvas.width = 721
        updated.canvas.offsetY = -15
        store.save(updated, for: 20)

        let reopened = DisplayProfileStore(defaults: defaults)
        reopened.remember(.init(displayID: 10, uuid: "A"))
        #expect(reopened.profile(for: 10) == updated)
        updated.enabledWidgets = []
        reopened.save(updated, for: 10)
        reopened.remember(.init(displayID: 20, uuid: "A"))
        #expect(reopened.profile(for: 20).orderedWidgets(layout: .compact).isEmpty)
    }

    @Test("主屏已有空布局，副屏断开回退、换编号再接回并重启后仍分别记忆")
    func independentCustomLayoutsSurviveFallbackAndReconnect() throws {
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = DisplaySelectionIdentity(displayID: 10, uuid: "A")
        let b = DisplaySelectionIdentity(displayID: 20, uuid: "B")
        store.remember(b)
        var empty = DisplayProfile()
        empty.useCustomLayout(layout: .regular)
        empty.enabledWidgets = []
        empty.gridColumns = 2
        empty.gridRows = 4
        store.save(empty, for: 20)

        store.remember(a)
        var strip = DisplayProfile()
        strip.useCustomLayout(layout: .compact)
        strip.enabledWidgets = [.aiQuota, .cpu, .clock]
        strip.widgetSpans = [.aiQuota: 2]
        strip.gridColumns = 4
        strip.gridRows = 1
        strip.canvas.mode = .custom
        strip.canvas.width = 1280
        strip.canvas.anchor = .topLeft
        store.save(strip, for: 10)
        #expect(store.resolveSelection(in: [b]) == nil)
        store.remember(b, inheritIfNew: true)
        #expect(store.profile(for: 20) == empty)

        let reopened = DisplayProfileStore(defaults: defaults)
        let restored = DisplaySelectionIdentity(displayID: 30, uuid: "A")
        #expect(reopened.resolveSelection(in: [restored, b]) == b)
        reopened.remember(restored)
        #expect(reopened.profile(for: 30) == strip)
        reopened.remember(.init(displayID: 10, uuid: "B"))
        #expect(reopened.profile(for: 10) == empty)
        #expect(reopened.profile(for: 10).orderedWidgets(layout: .compact).isEmpty)
    }

    @Test("明确换屏前保存原屏解锁拖动后的画布，重启后仅原屏恢复")
    func saveEditedCanvasOnExplicitSwitch() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let binder = DisplayBinder(store: store, screenProvider: { [screen] }, observeSystemChanges: false)
        binder.bind(to: screen)
        var profile = DisplayProfile()
        profile.canvas.cornerRadius = 17
        profile.gridRows = 3
        store.save(profile, for: screen.displayID)
        let edited = NSRect(x: screen.frame.minX + 22, y: screen.frame.minY + 14, width: 420, height: 160)
        binder.unlockedDisplayID = screen.displayID
        binder.editedWindowFrame = { _ in edited }
        let nextID = screen.displayID &+ 1000
        binder.saveEditedCanvas(beforeSwitchTo: nextID)
        store.remember(.init(displayID: nextID, uuid: "other-display"))
        #expect(store.profile(for: nextID) == DisplayProfile())

        let reopened = DisplayProfileStore(defaults: defaults)
        reopened.remember(screen)
        profile.canvas = .capture(windowFrame: edited, screenFrame: screen.frame, previous: profile.canvas)
        #expect(reopened.profile(for: screen.displayID) == profile)
    }

    @Test("拖动及缩放在手势结束时保存，拔屏并重启后恢复最后一次编辑")
    func completedEditsSurviveUnplug() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        var screens = [screen]
        let binder = DisplayBinder(store: store, screenProvider: { screens }, observeSystemChanges: false)
        binder.bind(to: screen)
        let initial = NSRect(x: screen.frame.minX + 50, y: screen.frame.minY + 40, width: 500, height: 240)
        let window = NSWindow(contentRect: initial, styleMask: [.borderless], backing: .buffered, defer: false)
        binder.unlockedDisplayID = screen.displayID
        binder.editedWindowFrame = { _ in window.frame }
        let editing = WindowEditingController()
        editing.window = window
        editing.onEditEnded = { binder.saveEditedCanvas() }
        editing.beginDrag()
        editing.drag(translation: CGSize(width: 20, height: 10))
        #expect(store.profile(for: screen.displayID).canvas.mode == .fullScreen)
        editing.endDrag()
        let moved = CanvasConfig.capture(windowFrame: window.frame, screenFrame: screen.frame, previous: .init())
        #expect(store.profile(for: screen.displayID).canvas == moved)

        editing.beginResize()
        editing.resize(translation: CGSize(width: -42, height: 20))
        editing.endResize()
        let resized = CanvasConfig.capture(windowFrame: window.frame, screenFrame: screen.frame, previous: moved)
        #expect(resized != moved)
        #expect(binder.unlockedDisplayID == screen.displayID)
        screens = []
        binder.rebind()
        let reopened = DisplayProfileStore(defaults: defaults)
        #expect(reopened.profile(for: screen.displayID).canvas == resized)
    }

    @Test("锁定、同屏、断线、身份不符和临时调试绑定都不写窗口位置")
    func unsafeCanvasCaptureIsSkipped() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        var screens = [screen]
        let binder = DisplayBinder(store: store, screenProvider: { screens }, observeSystemChanges: false)
        binder.bind(to: screen)
        let nextID = screen.displayID &+ 1000
        var reads = 0
        binder.editedWindowFrame = { _ in
            reads += 1
            return NSRect(x: 0, y: 0, width: 480, height: 160)
        }
        binder.saveEditedCanvas(beforeSwitchTo: nextID)
        binder.unlockedDisplayID = screen.displayID
        binder.saveEditedCanvas(beforeSwitchTo: screen.displayID)
        screens = []
        binder.saveEditedCanvas(beforeSwitchTo: nextID)
        screens = [screen]
        store.boundUUID = "reused-display-id"
        binder.saveEditedCanvas(beforeSwitchTo: nextID)
        store.remember(screen)
        #expect(reads == 0)
        binder.editedWindowFrame = { $0.frame }
        binder.saveEditedCanvas(beforeSwitchTo: nextID)
        #expect(store.profile(for: screen.displayID).canvas.mode == .fullScreen)
        binder.editedWindowFrame = { _ in
            reads += 1
            return nil
        }
        binder.bind(to: screen, persist: false)
        binder.unlockedDisplayID = screen.displayID
        binder.saveEditedCanvas(beforeSwitchTo: nextID)
        #expect(reads == 0)
        #expect(store.profile(for: screen.displayID) == DisplayProfile())
    }

    @Test("断屏时不把用户的编辑写到不存在的零号屏幕")
    func noPhantomDisplayProfile() throws {
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.save(DisplayProfile(), for: 0)
        #expect(defaults.data(forKey: "display.0") == nil)
    }

    @Test("拔屏后不改选，按下显示时即使重连通知尚未到达也恢复原屏")
    func showReadsLiveInventoryBeforeFallingBack() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        var screens = [screen]
        let binder = DisplayBinder(store: store, screenProvider: { screens }, observeSystemChanges: false)
        binder.bind(to: screen)
        var profile = DisplayProfile()
        profile.useCustomLayout(layout: .compact)
        profile.enabledWidgets = [.gpu, .memory]
        store.save(profile, for: screen.displayID)
        screens = []
        binder.rebind()
        #expect(!binder.canShow)
        #expect(!binder.prepareForShow())
        #expect(store.boundIdentity == screen.selectionIdentity)
        screens = [screen]
        #expect(binder.prepareForShow())
        #expect(binder.target?.displayID == screen.displayID)
        #expect(store.profile(for: screen.displayID) == profile)
    }

    @Test("原屏缺席时只有主动显示才改记主屏，主屏已有配置优先，否则独立继承旧配置", arguments: [false, true])
    func onlyExplicitShowAdoptsPrimary(existingPrimary: Bool) throws {
        let primary = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = DisplaySelectionIdentity(displayID: primary.displayID &+ 1000, uuid: "missing")
        var external = DisplayProfile()
        external.useCustomLayout(layout: .regular)
        external.enabledWidgets = [.cpu, .clock]
        external.skin = .matrix
        var local = DisplayProfile()
        local.scale = 1.5
        if existingPrimary { store.save(local, for: primary.displayID) }
        store.save(external, for: try #require(old.displayID))
        store.boundDisplayID = old.displayID
        store.boundUUID = old.uuid
        let binder = DisplayBinder(store: store, screenProvider: { [primary] }, observeSystemChanges: false)
        #expect(!binder.bindInitial())
        binder.rebind()
        #expect(binder.canShow && binder.target == nil)
        #expect(store.boundIdentity == old)
        #expect(binder.prepareForShow())
        #expect(binder.target?.displayID == primary.displayID)
        #expect(store.boundIdentity == primary.selectionIdentity)
        #expect(store.profile(for: primary.displayID) == (existingPrimary ? local : external))
        store.save(DisplayProfile(), for: primary.displayID)
        let reopened = DisplayProfileStore(defaults: defaults)
        #expect(reopened.boundIdentity.resolve(in: [old, primary.selectionIdentity]) == primary.selectionIdentity)
        reopened.remember(.init(displayID: 88, uuid: old.uuid))
        #expect(reopened.profile(for: 88) == external)
    }

    @Test("首次使用、无屏幕与临时调试绑定不自动写主屏")
    func firstRunAndTransientNeverFallBack() throws {
        let primary = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        var screens = [primary]
        let binder = DisplayBinder(store: store, screenProvider: { screens }, observeSystemChanges: false)
        #expect(!binder.prepareForShow())
        #expect(!binder.hasRememberedSelection)
        let saved = DisplaySelectionIdentity(displayID: 101, uuid: "missing")
        store.remember(saved)
        binder.bind(to: primary, persist: false)
        screens = []
        #expect(!binder.prepareForShow())
        screens = [primary]
        #expect(binder.prepareForShow())
        #expect(store.boundIdentity == saved)
    }

    @Test("复用数字编号的另一块屏有独立偏好，切回原屏仍恢复原来的配置")
    func reusedDisplayIDDoesNotLeakPreferences() throws {
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        var first = DisplayProfile()
        first.skin = .matrix
        store.save(first, for: 10)
        store.boundDisplayID = 10
        store.boundUUID = "A"
        store.remember(.init(displayID: 10, uuid: "B"))
        #expect(store.profile(for: 10) == DisplayProfile())
        var second = DisplayProfile()
        second.scale = 1.25
        store.save(second, for: 10)
        store.remember(.init(displayID: 20, uuid: "A"))
        #expect(store.profile(for: 20) == first)
        store.remember(.init(displayID: 11, uuid: "B"))
        #expect(store.profile(for: 11) == second)
    }

    @Test("两台同 UUID 的显示器分别保存设置，拔掉其中一台不能改选另一台")
    func duplicateUUIDRequiresKnownIDAndSeparateProfiles() throws {
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = DisplaySelectionIdentity(displayID: 10, uuid: "same")
        let b = DisplaySelectionIdentity(displayID: 20, uuid: "same")
        var custom = DisplayProfile()
        custom.useCustomLayout(layout: .compact)
        store.remember(a)
        store.save(custom, for: 10)
        #expect(store.resolveSelection(in: [b, a]) == a)
        #expect(store.profile(for: 10) == custom)
        #expect(store.resolveSelection(in: [b]) == nil)
        store.remember(b)
        #expect(store.profile(for: 20) == DisplayProfile())
        var other = DisplayProfile()
        other.scale = 0.75
        store.save(other, for: 20)
        let reopened = DisplayProfileStore(defaults: defaults)
        #expect(reopened.resolveSelection(in: [a]) == nil)
        #expect(reopened.profile(for: 20) == other)
        #expect(reopened.profile(for: 10) == custom)
        reopened.remember(a)
        #expect(reopened.profile(for: 10) == custom)
    }

    @Test("切换至主屏之后才发现副屏 UUID 冲突，原副屏的自定义档也要保留")
    func inactiveDisplayKeepsProfileWhenDuplicateAppears() throws {
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = DisplaySelectionIdentity(displayID: 10, uuid: "shared")
        let other = DisplaySelectionIdentity(displayID: 20, uuid: "shared")
        let primary = DisplaySelectionIdentity(displayID: 30, uuid: "primary")
        var custom = DisplayProfile()
        custom.useCustomLayout(layout: .compact)
        custom.gridColumns = 6
        store.remember(original)
        store.save(custom, for: 10)
        store.remember(primary)

        let reopened = DisplayProfileStore(defaults: defaults)
        #expect(reopened.resolveSelection(in: [primary, other, original]) == primary)
        reopened.remember(other)
        #expect(reopened.profile(for: 20) == DisplayProfile())
        reopened.remember(original)
        #expect(reopened.profile(for: 10) == custom)
    }

    @Test("绑定没有变化时不重复发布 target；缺席和恢复各发布一次")
    func unchangedRebindDoesNotPublishTargetAgain() throws {
        let screen = try #require(NSScreen.screens.first)
        let (suite, defaults, store) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        var screens = [screen]
        let binder = DisplayBinder(store: store, screenProvider: { screens }, observeSystemChanges: false)
        binder.bind(to: screen)
        var updates: [CGDirectDisplayID?] = []
        let observation = binder.$target.dropFirst().sink { updates.append($0?.displayID) }
        defer { observation.cancel() }
        binder.rebind()
        #expect(updates.isEmpty)
        screens = []
        binder.rebind()
        screens = [screen]
        binder.rebind()
        binder.rebind()
        #expect(updates == [nil, screen.displayID])
    }
}

@Suite("显示器身份与旧档安全迁移")
struct DisplaySelectionIdentityTests {
    @Test("已知 UUID 缺席时不使用复用 ID 或同型号屏，新数字 ID 按同一 UUID 恢复")
    func hardwareUUIDWinsOverReusedNumericID() {
        let original = DisplaySelectionIdentity(displayID: 10, uuid: "physical-A")
        let other = DisplaySelectionIdentity(displayID: 10, uuid: "physical-B")
        #expect(original.resolve(in: [other]) == nil)
        let recovered = DisplaySelectionIdentity(displayID: 20, uuid: "physical-A")
        #expect(original.resolve(in: [other, recovered]) == recovered)
        let selectedB = DisplaySelectionIdentity(displayID: 30, uuid: "physical-B")
        #expect(selectedB.resolve(in: [recovered, selectedB]) == selectedB)
    }

    @Test("没有 UUID 的旧记录只认仍存在的数字 ID；身份不唯一时不猜")
    func legacyAndAmbiguousIdentityAreConservative() {
        let legacy = DisplaySelectionIdentity(displayID: 10, uuid: nil)
        #expect(legacy.resolve(in: [.init(displayID: 20, uuid: "physical-A")]) == nil)
        #expect(legacy.resolve(in: [.init(displayID: 10, uuid: "physical-A")])?.displayID == 10)
        let uuid = DisplaySelectionIdentity(displayID: 10, uuid: "physical-A")
        #expect(uuid.resolve(in: [.init(displayID: 20, uuid: "physical-A"), .init(displayID: 30, uuid: "physical-A")]) == nil)
        let sharedUUIDScreens = [DisplaySelectionIdentity(displayID: 10, uuid: "physical-A"),
                                DisplaySelectionIdentity(displayID: 30, uuid: "physical-A")]
        #expect(uuid.resolve(in: sharedUUIDScreens)?.displayID == 10)
        #expect(uuid.resolve(in: [.init(displayID: 10, uuid: "physical-B")]) == nil)
    }

    @Test("同 UUID 的最新设置优先，保留不同编号的旧版数字档")
    func migrateBoundLegacyProfileWithoutOverwritingNumericArchives() throws {
        let suite = "bardesk.tests.identity-copy.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        var original = DisplayProfile()
        original.scale = 1.5
        original.background = "jade-mist"
        store.save(original, for: 10)
        store.boundDisplayID = 10
        store.boundUUID = "physical-A"
        store.remember(.init(displayID: 20, uuid: "physical-A"))
        #expect(store.boundDisplayID == 20)
        #expect(store.profile(for: 10) == original)
        #expect(store.profile(for: 20) == original)

        var existing = DisplayProfile()
        existing.scale = 0.75
        store.save(existing, for: 30)
        store.remember(.init(displayID: 30, uuid: "physical-A"))
        #expect(store.boundDisplayID == 30)
        #expect(store.profile(for: 30) == original)
        let archive = try #require(defaults.data(forKey: "display.30"))
        #expect(try JSONDecoder().decode(DisplayProfile.self, from: archive) == existing)
        #expect(store.boundIdentity.resolve(in: [.init(displayID: 40, uuid: "physical-B")]) == nil)
        #expect(store.boundDisplayID == 30)
        #expect(defaults.data(forKey: "display.40") == nil)
        // 新编号下未被采用的旧档仍可由原用户明确选回的另一块屏迁入。
        store.remember(.init(displayID: 30, uuid: "physical-B"))
        #expect(store.profile(for: 30) == existing)
    }
}
