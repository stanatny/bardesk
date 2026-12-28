import SwiftUI

extension Notification.Name {
    static let quotaRefreshRequested = Notification.Name("bardesk.quota.refresh")
    static let quotaTurnPage = Notification.Name("bardesk.quota.page")
    static let quotaCredentialChanged = Notification.Name("bardesk.quota.credentialChanged")
}

struct QuotaContext: Equatable {
    var display: UInt32 = 0
    var displayUUID: String? = nil
    var identity: DisplaySelectionIdentity { .init(displayID: display, uuid: displayUUID) }
    var preferences = QuotaPreferences()
    var preview: QuotaPage?
    // 全选时只合并查询和缓存，显示偏好与翻页仍使用本屏身份。
    var sharedRefreshIdentity: DisplaySelectionIdentity? = nil
    var refreshIdentity: DisplaySelectionIdentity { sharedRefreshIdentity ?? identity }
}

private enum QuotaKey: EnvironmentKey {
    static let defaultValue = QuotaContext()
}

// 仅在锁定的浮屏上开启。解锁时把鼠标交还给窗口拖动，不改变额度查询的生命周期。
private enum QuotaClickKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var quotaClickEnabled: Bool {
        get { self[QuotaClickKey.self] }
        set { self[QuotaClickKey.self] = newValue }
    }

    var quotaContext: QuotaContext {
        get { self[QuotaKey.self] }
        set { self[QuotaKey.self] = newValue }
    }
}

/// 只有同一块屏幕、同一套显示与授权设置内的翻页才允许保留上一页做过渡。
struct QuotaTransitionScope: Hashable {
    let identity: DisplaySelectionIdentity
    let preferences: QuotaPreferences
    let span: Int

    init?(_ request: QuotaStore.Request, reduceMotion: Bool, lowPower: Bool) {
        let context = request.context
        guard request.canAdvance, !reduceMotion, !lowPower else { return nil }
        identity = context.identity
        preferences = context.preferences
        span = QuotaSpread.sourcesPerPage(span: request.span)
    }
}

struct QuotaHost: View {
    private struct LoginRetry {
        let identity: DisplaySelectionIdentity
        let source: QuotaSource
    }

    let span: Int
    let unit: CGFloat
    let regular: Bool
    let matrix: Bool
    var contentMaxHeight: CGFloat? = nil
    var dialTextScale: CGFloat = 1
    @Environment(\.quotaClickEnabled) private var clickEnabled
    @Environment(\.quotaContext) private var context
    @Environment(\.bardeskStaticRender) private var staticRender
    @ObservedObject private var motion = MotionEnvironment.shared
    @StateObject private var store = QuotaStore(cache: .dashboard, canRead: { MotionEnvironment.shared.renderingAllowed })

    var body: some View {
        let request = QuotaStore.Request(context: context,
                                         active: !staticRender && motion.renderingAllowed && context.display != 0 && context.preview == nil,
                                         span: span)
        let spread = QuotaPreview.spread(context: context, span: span) ?? store.spread(for: request)
        // 捕获这一页的标识，旧动画结束不能放行新一轮翻页。
        let turnID = store.turnID
        let tile = { (value: QuotaSpread) in
            QuotaTile(page: value.first, span: span, unit: unit, regular: regular, matrix: matrix,
                      companion: value.second, dialTextScale: dialTextScale)
        }
        // 生命周期和通知订阅放在过渡之外，旧页移除时不能暂停新页的计时器。
        ZStack {
            if !staticRender, let scope = QuotaTransitionScope(request, reduceMotion: motion.reduceMotion,
                                                              lowPower: motion.lowPower) {
                QuotaPrism(spread: spread, direction: store.direction, tile: tile) {
                    store.didPresent(turnID)
                }
                .id(scope)
            } else {
                tile(spread)
                    .onChange(of: turnID, initial: true) { _, id in store.didPresent(id) }
            }
        }
        .frame(maxHeight: contentMaxHeight)
        .frame(maxHeight: .infinity)
        .overlay {
            // 按整块组件平分热区，覆盖双格与上下留白。转场中的两面共用同一组按钮。
            if clickEnabled && request.canAdvance {
                QuotaPageControls { store.turn($0) }
            }
        }
        .modifier(QuotaLoginControls { source in
            guard request.active, clickEnabled, spread.sources.contains(source) else { return }
            let retry = LoginRetry(identity: context.refreshIdentity, source: source)
            NotificationCenter.default.post(name: .quotaRefreshRequested, object: retry)
        })
        .onChange(of: request, initial: true) { _, next in store.configure(next) }
        .onDisappear { store.pause() }
        .onReceive(NotificationCenter.default.publisher(for: .quotaRefreshRequested)) { event in
            if let retry = event.object as? LoginRetry {
                if retry.identity == context.refreshIdentity { store.refresh(afterSignIn: retry.source) }
            } else if event.object == nil {
                store.refresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .quotaCredentialChanged)) { event in
            if let source = event.object as? QuotaSource { store.credentialChanged(source) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .quotaTurnPage)) { event in
            store.turn(event.object as? Int ?? 1)
        }
    }
}

struct QuotaPageControls: View {
    @Environment(\.l10n) private var l10n
    let turn: (Int) -> Void

    var body: some View {
        let zh = l10n.lang == .zhHans
        HStack(spacing: 0) {
            QuotaHitButton(label: zh ? "查看上一页 AI 额度" : "Show previous AI quota page") { turn(-1) }
            QuotaHitButton(label: zh ? "查看下一页 AI 额度" : "Show next AI quota page") { turn(1) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// 原生按钮处理按下和释放，浮屏未获得焦点时第一次点击也能生效。
private struct QuotaHitButton: NSViewRepresentable {
    let label: String
    var busy = false
    let action: () -> Void

    final class Button: NSButton {
        var onPress: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        @objc func press() { onPress?() }
    }

    func makeNSView(context: Context) -> Button {
        let button = Button(frame: .zero)
        button.isBordered = false
        button.isTransparent = true
        button.title = ""
        button.target = button
        button.action = #selector(Button.press)
        return button
    }

    func updateNSView(_ button: Button, context: Context) {
        button.onPress = busy ? nil : action
        button.isEnabled = !busy
        button.setAccessibilityLabel(label)
        button.toolTip = label
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Button, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

/// 由各皮肤上报按钮的实际位置，避免为不同屏幕尺寸重复计算命中区域。
struct QuotaLoginTargets: PreferenceKey {
    struct Target {
        let bounds: Anchor<CGRect>
        let loading: Bool
    }
    static let defaultValue: [QuotaSource: Target] = [:]
    static func reduce(value: inout [QuotaSource: Target], nextValue: () -> [QuotaSource: Target]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct QuotaLoginControls: ViewModifier {
    @Environment(\.l10n) private var l10n
    let retry: (QuotaSource) -> Void

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(QuotaLoginTargets.self) { targets in
            if !targets.isEmpty {
                GeometryReader { geo in
                    ForEach(targets.keys.sorted(by: { $0.rawValue < $1.rawValue })) { source in
                        if let target = targets[source] {
                            let frame = geo[target.bounds]
                            let label = l10n.lang == .zhHans
                                ? "重新拉取 \(source.title) 额度" : "Refresh \(source.title) quota"
                            QuotaHitButton(label: label, busy: target.loading) { retry(source) }
                                .frame(width: frame.width, height: frame.height)
                                .position(x: frame.midX, y: frame.midY)
                        }
                    }
                }
            }
        }
    }
}

/// 与仪表盘格子的生命周期一致。界面翻页、倒计时和联网查询分别计时。
@MainActor
final class QuotaStore: ObservableObject {
    struct Request: Equatable {
        let context: QuotaContext
        var active: Bool
        var span: Int = 1

        var pageCount: Int { QuotaSpread.pageCount(sourceCount: context.preferences.sources.count, span: span) }
        var canAdvance: Bool { active && pageCount > 1 }
    }

    private let cache: QuotaRefreshCache
    private let reader: QuotaRouter.Read?
    private let canRead: @MainActor () -> Bool
    private var request: Request?
    private var ticker: Timer?
    private var nextRefresh = Date.distantPast
    private var nextRotation = Date.distantFuture
    private var generation = UUID()
    private var loadingSources: Set<QuotaSource> = []
    private var index = 0
    private(set) var turnID: UUID?
    private(set) var direction: QuotaTurnDirection = .forward
    private var readings: [QuotaSource: QuotaReading] = [:]
    private var failures: [QuotaSource: QuotaIssue] = [:]
    @Published private var now = Date()

    init(cache: QuotaRefreshCache? = nil, canRead: @escaping @MainActor () -> Bool = { true },
         reader: QuotaRouter.Read? = nil) {
        self.cache = cache ?? QuotaRefreshCache()
        self.canRead = canRead
        self.reader = reader
    }

    deinit { ticker?.invalidate() }

    func page(for input: Request) -> QuotaPage {
        spread(for: input).first
    }

    func spread(for input: Request) -> QuotaSpread {
        // 切屏时，SwiftUI 的首帧可能先于 onChange。新屏不得闪现旧屏读数。
        let same = request?.context == input.context
        let prefs = input.context.preferences
        let oldSize = QuotaSpread.sourcesPerPage(span: request?.span ?? input.span)
        let size = QuotaSpread.sourcesPerPage(span: input.span)
        let projectedIndex = same ? index * oldSize / size : 0
        let connected = Set(prefs.sources.filter { prefs.access($0) == .direct })
        let fetching = input.active && canRead() ? (same ? loadingSources.intersection(connected) : connected) : []
        let retryDates = same ? Dictionary(uniqueKeysWithValues: prefs.sources.compactMap { source in
            cache.retryAt(source, in: input.context).map { (source, $0) }
        }) : [:]
        let issues = same ? failures : Dictionary(uniqueKeysWithValues:
            prefs.sources.filter { prefs.access($0) == .unconfigured }.map { ($0, QuotaIssue.unconfigured) })
        return .make(preferences: prefs, index: projectedIndex, span: input.span,
                     readings: same ? readings : [:], issues: issues, loadingSources: fetching,
                     retryDates: retryDates, now: now)
    }

    func configure(_ input: Request) {
        guard input != request else { return }
        let previous = request
        let old = request?.context
        let prefs = input.context.preferences
        let selectionChanged = input.context.identity != old?.identity || prefs.sources != old?.preferences.sources
            || prefs.connections != old?.preferences.connections
        if selectionChanged || input.context.refreshIdentity != old?.refreshIdentity {
            generation = UUID()
            loadingSources = []
        }
        // 与转场视图的身份保持一致。单独改变共享查询身份时，原来的翻页仍在进行。
        if selectionChanged || prefs != old?.preferences || input.span != previous?.span || !input.active {
            turnID = nil
        }
        if selectionChanged {
            index = 0
        } else if let previous, previous.span != input.span {
            // 宽度变化仍包含原先查看的来源，不作废缓存或重复发起正在进行的查询。
            let anchor = index * QuotaSpread.sourcesPerPage(span: previous.span)
            index = min(input.pageCount - 1, anchor / QuotaSpread.sourcesPerPage(span: input.span))
        }
        request = input
        ticker?.invalidate()
        applySnapshot(input.context)
        guard input.active, !prefs.sources.isEmpty else { return }
        scheduleRotation()
        refresh(force: false, at: now)
        scheduleTick()
    }

    private func applySnapshot(_ context: QuotaContext, at date: Date = Date()) {
        let snapshot = cache.snapshot(context, excluding: loadingSources)
        readings = snapshot.batch.readings
        failures = snapshot.batch.issues
        nextRefresh = snapshot.next
        now = date
    }

    // 以最近的翻页或刷新时间为准。手动翻页后从该时刻重新计时，不等待下一个轮询周期。
    private func scheduleTick() {
        ticker?.invalidate()
        guard request?.active == true else { return }
        let refresh = canRead() ? nextRefresh : Date.distantFuture
        let deadline = min(nextRotation, refresh, now.addingTimeInterval(30))
        ticker = Timer.scheduledTimer(withTimeInterval: max(0.05, deadline.timeIntervalSinceNow),
                                      repeats: false) { [weak self] _ in
            Task { @MainActor in self?.tick(at: Date()) }
        }
    }

    func pause() {
        ticker?.invalidate()
        ticker = nil
        turnID = nil
        request?.active = false
    }

    private func scheduleRotation() {
        guard let request, request.canAdvance,
              loadingSources.isEmpty || !readings.isEmpty || !failures.isEmpty,
              QuotaPreferences.rotationOptions.contains(request.context.preferences.rotationSeconds) else {
            nextRotation = .distantFuture
            return
        }
        nextRotation = now.addingTimeInterval(Double(request.context.preferences.rotationSeconds))
    }

    func turn(_ delta: Int, at date: Date = Date()) {
        // 先占用本组件的翻页机会，连同 SwiftUI 更新前同一轮事件里的点击一起拦住。
        guard let request, request.canAdvance, turnID == nil else { return }
        let count = request.pageCount
        let step = delta % count
        guard step != 0 else { return }
        turnID = UUID()
        direction = step > 0 ? .forward : .backward
        index = (index + step + count) % count
        now = date
        scheduleRotation()
        scheduleTick()
    }

    func didPresent(_ id: UUID?) {
        guard let id, id == turnID else { return }
        turnID = nil
    }

    func tick(at date: Date) {
        guard request?.active == true else { return }
        if date >= nextRotation {
            if turnID == nil {
                turn(1, at: date)
            } else {
                // 显示延迟跨过自动翻页期限时跳过本次，不补翻或反复唤醒。
                now = date
                scheduleRotation()
            }
        }
        if date >= nextRefresh { refresh(force: false, at: date) }
        if date.timeIntervalSince(now) >= 30 { now = date }
        scheduleTick()
    }

    func credentialChanged(_ source: QuotaSource) {
        guard let context = request?.context,
              context.preferences.sources.contains(where: { $0.sharesConnection(with: source) }) else { return }
        generation = UUID()
        loadingSources = []
        applySnapshot(context)
        if nextRotation == .distantFuture { scheduleRotation() }
        refresh(force: false, at: now)
        scheduleTick()
    }

    // 菜单手动刷新全部，卡片重试只查询已授权的同服务模型组。重复点击仍复用在途请求。
    func refresh(force: Bool = true, afterSignIn source: QuotaSource? = nil, at date: Date = Date()) {
        guard let request, request.active, canRead() else { return }
        var scope = request.context
        if let source {
            guard failures[source] == .signIn, scope.preferences.access(source) == .direct else { return }
            scope.preferences.sources.removeAll { $0.provider != source.provider }
        }
        let sources = cache.loadingSources(scope, at: date, force: force).subtracting(loadingSources)
        guard !sources.isEmpty else {
            // 另一个组件可能已经替本屏完成刷新，更新本地计时，避免按旧期限反复唤醒。
            if date >= nextRefresh { applySnapshot(request.context, at: date) }
            return
        }
        if readings.isEmpty && failures.isEmpty { nextRotation = .distantFuture }
        loadingSources.formUnion(sources)
        applySnapshot(request.context, at: date)
        if source != nil && spread(for: request).sources.contains(where: sources.contains) {
            // 用户点击时重新计时，避免临近自动翻页，看不到重试结果。
            scheduleRotation()
            scheduleTick()
        }
        let id = generation

        // 按服务独立写回和计时。钥匙串等待授权时，其他服务仍可按期更新或手动刷新。
        let ordered = request.context.preferences.sources.filter(sources.contains)
        for group in Dictionary(grouping: ordered, by: \.provider).values {
            Task { [weak self, cache, reader] in
                guard self?.generation == id else { return }
                if self?.request?.active == true, self?.canRead() == true {
                    var subset = request.context
                    subset.preferences.sources = group
                    await cache.fetch(subset, at: date, force: force, read: reader)
                }
                guard let self, id == self.generation, let context = self.request?.context else { return }
                self.loadingSources.subtract(group)
                self.applySnapshot(context)
                if self.nextRotation == .distantFuture { self.scheduleRotation() }
                self.scheduleTick()
            }
        }
    }
}
