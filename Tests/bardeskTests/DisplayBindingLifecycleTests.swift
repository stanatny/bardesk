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

    @Test("同 UUID 的新数字 ID 只在目标无档时复制，保留原档且不覆盖已有目标档")
    func profileCopyIsLimitedToConfirmedIdentityAndEmptyDestination() throws {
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
        store.resolvedIdentity(.init(displayID: 20, uuid: "physical-A"))
        #expect(store.boundDisplayID == 20)
        #expect(store.profile(for: 10) == original)
        #expect(store.profile(for: 20) == original)

        var existing = DisplayProfile()
        existing.scale = 0.75
        store.save(existing, for: 30)
        store.resolvedIdentity(.init(displayID: 30, uuid: "physical-A"))
        #expect(store.boundDisplayID == 30)
        #expect(store.profile(for: 30) == existing)
        #expect(store.profile(for: 20) == original)
        store.resolvedIdentity(.init(displayID: 40, uuid: "physical-B"))
        #expect(store.boundDisplayID == 30)
        #expect(defaults.data(forKey: "display.40") == nil)
    }
}
