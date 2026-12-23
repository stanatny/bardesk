import SwiftUI

extension Notification.Name {
    static let quotaRefreshRequested = Notification.Name("bardesk.quota.refresh")
    static let quotaTurnPage = Notification.Name("bardesk.quota.page")
    static let quotaCredentialChanged = Notification.Name("bardesk.quota.credentialChanged")
}

struct QuotaContext: Equatable {
    var display: UInt32 = 0
    var preferences = QuotaPreferences()
    var preview: QuotaPage?
}

private enum QuotaKey: EnvironmentKey {
    static let defaultValue = QuotaContext()
}
extension EnvironmentValues {
    var quotaContext: QuotaContext {
        get { self[QuotaKey.self] }
        set { self[QuotaKey.self] = newValue }
    }
}

/// 只有同一块屏幕、同一套显示与授权设置内的翻页才允许保留上一页做过渡。
struct QuotaTransitionScope: Hashable {
    let display: UInt32
    let preferences: QuotaPreferences

    init?(_ request: QuotaStore.Request, reduceMotion: Bool, lowPower: Bool) {
        let context = request.context
        guard request.active, !reduceMotion, !lowPower, context.preferences.sources.count > 1 else { return nil }
        display = context.display
        preferences = context.preferences
    }
}

struct QuotaHost: View {
    let span: Int
    let unit: CGFloat
    let regular: Bool
    let matrix: Bool
    @Environment(\.quotaContext) private var context
    @Environment(\.bardeskStaticRender) private var staticRender
    @ObservedObject private var motion = MotionEnvironment.shared
    @StateObject private var store = QuotaStore(canRead: { MotionEnvironment.shared.renderingAllowed })

    var body: some View {
        let request = QuotaStore.Request(context: context,
                                         active: motion.renderingAllowed && context.display != 0 && context.preview == nil)
        let page = context.preview ?? store.page(for: request)
        let tile = { (value: QuotaPage) in
            QuotaTile(page: value, span: span, unit: unit, regular: regular, matrix: matrix)
        }
        // 生命周期和通知订阅放在过渡之外，旧页移除时不能暂停新页的计时器。
        ZStack {
            if !staticRender, let scope = QuotaTransitionScope(request, reduceMotion: motion.reduceMotion,
                                                              lowPower: motion.lowPower) {
                QuotaPrism(page: page, direction: store.direction, tile: tile)
                    .id(scope)
            } else {
                tile(page)
            }
        }
        .onChange(of: request, initial: true) { _, next in store.configure(next) }
        .onDisappear { store.pause() }
        .onReceive(NotificationCenter.default.publisher(for: .quotaRefreshRequested)) { _ in store.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .quotaCredentialChanged)) { event in
            if let source = event.object as? QuotaSource { store.credentialChanged(source) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .quotaTurnPage)) { event in
            store.turn(event.object as? Int ?? 1)
        }
    }
}

/// 与仪表盘格子的生命周期一致。界面翻页、倒计时和联网查询分别计时。
@MainActor
final class QuotaStore: ObservableObject {
    struct Request: Equatable {
        let context: QuotaContext
        var active: Bool
    }

    private let reader: QuotaRouter.Read?
    private let canRead: @MainActor () -> Bool
    private var request: Request?
    private var ticker: Timer?
    private var nextRefresh = Date.distantPast
    private var nextRotation = Date.distantFuture
    private var generation = UUID()
    private var loading = false
    private var index = 0
    private(set) var direction: QuotaTurnDirection = .forward
    private var readings: [QuotaSource: QuotaReading] = [:]
    private var failures: [QuotaSource: QuotaIssue] = [:]
    @Published private var now = Date()

    init(canRead: @escaping @MainActor () -> Bool = { true },
         reader: QuotaRouter.Read? = nil) {
        self.canRead = canRead
        self.reader = reader
    }

    deinit { ticker?.invalidate() }

    func page(for input: Request) -> QuotaPage {
        // 切屏时，SwiftUI 的首帧可能先于 onChange。新屏不得闪现旧屏读数。
        let same = request?.context == input.context
        return .make(preferences: input.context.preferences,
                     index: same ? index : 0, readings: same ? readings : [:],
                     issues: same ? failures : [:], loading: same && loading, now: now)
    }

    func configure(_ input: Request) {
        guard input != request else { return }
        let old = request
        let prefs = input.context.preferences
        let previous = old?.context.preferences
        if input.context.display != old?.context.display || prefs.sources != previous?.sources
            || prefs.connections != previous?.connections {
            generation = UUID()
            loading = false
            readings.removeAll()
            failures.removeAll()
            index = 0
            nextRefresh = .distantPast
        }
        if previous?.refreshMinutes != prefs.refreshMinutes { nextRefresh = .distantPast }
        request = input
        ticker?.invalidate()
        guard input.active, !prefs.sources.isEmpty else { return }
        now = Date()
        scheduleRotation()
        if now >= nextRefresh { refresh() }
        scheduleTick()
    }

    // 以最近的翻页或刷新时间为准。手动翻页后从该时刻重新计时，不等待下一个轮询周期。
    private func scheduleTick() {
        ticker?.invalidate()
        guard request?.active == true else { return }
        let refresh = loading || !canRead() ? Date.distantFuture : nextRefresh
        let deadline = min(nextRotation, refresh, now.addingTimeInterval(30))
        ticker = Timer.scheduledTimer(withTimeInterval: max(0.05, deadline.timeIntervalSinceNow),
                                      repeats: false) { [weak self] _ in
            Task { @MainActor in self?.tick(at: Date()) }
        }
    }

    func pause() {
        ticker?.invalidate()
        ticker = nil
        request?.active = false
    }

    private func scheduleRotation() {
        guard let request, !(loading && readings.isEmpty && failures.isEmpty),
              request.context.preferences.sources.count > 1,
              QuotaPreferences.rotationOptions.contains(request.context.preferences.rotationSeconds) else {
            nextRotation = .distantFuture
            return
        }
        nextRotation = now.addingTimeInterval(Double(request.context.preferences.rotationSeconds))
    }

    func turn(_ delta: Int, at date: Date = Date()) {
        guard let request, request.active else { return }
        let count = page(for: request).count
        let step = delta % count
        if step != 0 { direction = step > 0 ? .forward : .backward }
        index = (index + step + count) % count
        now = date
        scheduleRotation()
        scheduleTick()
    }

    func tick(at date: Date) {
        guard request?.active == true else { return }
        if date >= nextRotation { turn(1, at: date) }
        if date >= nextRefresh { refresh() }
        if date.timeIntervalSince(now) >= 30 { now = date }
        scheduleTick()
    }

    func credentialChanged(_ source: QuotaSource) {
        guard let prefs = request?.context.preferences else { return }
        let affected = prefs.sources.filter { $0.provider == source.provider && prefs.access($0) == .direct }
        guard !affected.isEmpty else { return }
        generation = UUID()
        loading = false
        for item in affected {
            readings[item] = nil
            failures[item] = nil
        }
        nextRefresh = .distantPast
        now = Date()
        refresh()
    }

    func refresh() {
        guard let request, request.active, !loading, canRead() else { return }
        let prefs = request.context.preferences
        guard !prefs.sources.isEmpty else { return }
        // 初次查询耗时不占用首页的阅读时间。后续刷新保留当前翻页节奏。
        let initial = readings.isEmpty && failures.isEmpty
        if initial { nextRotation = .distantFuture }
        loading = true
        now = Date()
        let id = generation
        let reader = reader
        Task { [weak self] in
            let batch = await Task.detached(priority: .utility) {
                await QuotaRouter.fetch(prefs, read: reader)
            }.value
            guard let self, id == self.generation else { return }
            self.loading = false
            self.failures = batch.issues
            for (source, issue) in batch.issues where !issue.keepLastReading { self.readings[source] = nil }
            self.readings.merge(batch.readings) { _, fresh in fresh }
            let completed = Date()
            let minutes = self.request?.context.preferences.refreshMinutes ?? 15
            self.nextRefresh = completed.addingTimeInterval(Double(minutes) * 60)
            self.now = completed
            if initial { self.scheduleRotation() }
            self.scheduleTick()
        }
    }
}
