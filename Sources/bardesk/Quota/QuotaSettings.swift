import SwiftUI

/// 隔离编辑草稿。预览排版、勾选来源或取消时，均不改变当前屏的展示和读取授权。
@MainActor
final class QuotaDraft: ObservableObject {
    let identity: DisplaySelectionIdentity
    private let connections: QuotaConnections?
    @Published var preferences: QuotaPreferences
    @Published var span: Int
    @Published var search = ""
    @Published var choosingSources = false
    @Published var connecting: QuotaSource?
    @Published var verified = Set<QuotaSource>()

    var pending: [QuotaSource] { preferences.sources.filter { preferences.access($0) == .unconfigured } }

    func allowStatusLine(_ enabled: Bool) {
        guard preferences.sources.contains(.claude) else { return }
        setConnection(.claude, via: enabled ? .direct : .unconfigured)
        verified.remove(.claude)
    }

    func connected(_ source: QuotaSource, via mode: QuotaAccess) {
        guard preferences.sources.contains(source) else { return }
        setConnection(source, via: mode)
        if mode == .unconfigured { verified.remove(source) }
        else { verified.insert(source) }
    }

    private func setConnection(_ source: QuotaSource, via mode: QuotaAccess) {
        preferences.connections[source] = mode
        if mode == .direct {
            connections?.connect(source)
        } else {
            connections?.forget(source)
        }
    }

    func isConnected(_ source: QuotaSource) -> Bool { connections?.saved.access(source) == .direct }

    init(identity: DisplaySelectionIdentity, profile: DisplayProfile, proposedSpan: Int? = nil,
         store: DisplayProfileStore? = nil) {
        self.identity = identity
        connections = store?.quotaConnections
        preferences = connections?.preferences(for: profile.quota) ?? profile.quota
        span = proposedSpan ?? profile.widgetSpans[.aiQuota] ?? WidgetRegistry.descriptor(.aiQuota).defaultSpan
    }

    func select(_ source: QuotaSource, enabled: Bool) {
        if enabled {
            guard !preferences.sources.contains(source) else { return }
            preferences.connections[source] = isConnected(source) ? .direct : .unconfigured
            if preferences.periods[source] == nil { preferences.periods[source] = connections?.saved.periods[source] }
            preferences.sources.append(source)
        } else {
            preferences.sources.removeAll { $0 == source }
            preferences.connections[source] = nil
            verified.remove(source)
        }
    }

    func move(_ source: QuotaSource, by offset: Int) {
        guard let index = preferences.sources.firstIndex(of: source),
              preferences.sources.indices.contains(index + offset) else { return }
        move(fromOffsets: IndexSet(integer: index), toOffset: index + offset + (offset > 0 ? 1 : 0))
    }

    // List 的落点是移动前的插入位置。仅调整草稿顺序，连接与周期仍按来源标识保存。
    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard !offsets.isEmpty, offsets.allSatisfy(preferences.sources.indices.contains),
              (0...preferences.sources.count).contains(destination) else { return }
        preferences.sources.move(fromOffsets: offsets, toOffset: destination)
    }

    func saveSelection() {
        connections?.saveSelection(preferences)
    }

    /// 只更新本组件，保留编辑期间发生的其他设置变化。读数、凭据不进入适配档。
    func apply(to profile: inout DisplayProfile, layout: LayoutMode) {
        profile.quota = preferences
        guard !preferences.sources.isEmpty else {
            profile.disableWidget(.aiQuota, layout: layout)
            return
        }
        if !profile.orderedWidgets(layout: layout).contains(.aiQuota) {
            profile.enableWidget(.aiQuota, layout: layout)
        }
        profile.widgetSpans[.aiQuota] = span
    }
}

struct QuotaSettings: View {
    @ObservedObject var binder: DisplayBinder
    let screen: NSScreen
    let profile: DisplayProfile
    let proposedSpan: Int?

    var body: some View {
        QuotaSettingsEditor(profile: profile, proposedSpan: proposedSpan,
                            target: .init(screen: screen, hasBattery: binder.hasBattery,
                                          isCurrent: { binder.target?.selectionIdentity == $0 }))
    }
}

/// 离席页只管理共用来源，不把当前选中的日常屏幕当作保存目标。
struct QuotaSettingsEditor: View {
    struct Target {
        let screen: NSScreen
        let hasBattery: Bool?
        let isCurrent: (DisplaySelectionIdentity) -> Bool
    }

    @Environment(\.l10n) private var l10n
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var motion = MotionEnvironment.shared
    @StateObject private var draft: QuotaDraft
    private let target: Target?
    private let original: DisplayProfile

    init(profile: DisplayProfile = DisplayProfile(), proposedSpan: Int? = nil, target: Target? = nil) {
        self.target = target
        original = profile
        let identity = target?.screen.selectionIdentity ?? DisplaySelectionIdentity(displayID: nil, uuid: nil)
        _draft = StateObject(wrappedValue: QuotaDraft(identity: identity, profile: profile,
                                                     proposedSpan: proposedSpan, store: .shared))
    }

    private var zh: Bool { l10n.lang == .zhHans }
    private var sources: [QuotaSource] { draft.preferences.sources }
    private var layout: LayoutMode { target.map { original.resolveLayout(for: $0.screen) } ?? .compact }
    private var enabled: Bool { original.orderedWidgets(layout: layout).contains(.aiQuota) }

    var body: some View {
        let preview = target.map { previewGrid(canvas: original.canvasSize(of: $0.screen)) }
        VStack(spacing: 0) {
            HStack {
                Text(l10n.t(WidgetRegistry.descriptor(.aiQuota).title)).font(.title2.bold())
                Spacer()
                if let target {
                    Label(target.screen.displayName(l10n), systemImage: "display")
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                } else {
                    Label(zh ? "日常与离席共用" : "Shared by Daily and Away", systemImage: "link")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            Divider()
            if let source = draft.connecting {
                QuotaConnectView(source: source, draft: draft).id(source)
            } else {
                Form {
                    sourceSection(preview)
                    if let preview { layoutSection(preview) }
                    displaySection
                }
                .formStyle(.grouped)
                Divider()
                if let preview, !preview.overflow.isEmpty {
                    let names = preview.overflow.map { l10n.t(WidgetRegistry.descriptor($0).title) }
                    Label(l10n.f(.gridOverflow, names.joined(separator: zh ? "、" : ", ")), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.callout)
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                }
                actions(refreshVisible: preview?.overflow.contains(.aiQuota) == false && motion.renderingAllowed)
            }
        }
        .frame(width: 632, height: 636)
    }

    private func previewGrid(canvas: CGSize) -> GridLayout {
        var profile = original
        draft.apply(to: &profile, layout: layout)
        return GridLayoutEngine.resolve(
            widgets: profile.effectiveWidgets(layout: layout, hasBattery: target?.hasBattery),
            layout: layout, columns: profile.gridColumns, rows: profile.gridRows,
            spans: profile.widgetSpans, canvas: canvas
        )
    }

    private func effectiveSpan(_ grid: GridLayout) -> Int {
        grid.placements.first { $0.widget == .aiQuota }?.span ?? min(draft.span, grid.columns)
    }

    private func layoutSection(_ grid: GridLayout) -> some View {
        let span = effectiveSpan(grid)
        let pages = QuotaSpread.pageCount(sourceCount: sources.count, span: span)
        return Section {
            HStack {
                Text(l10n.t(.widgetWidth))
                Picker(l10n.t(.widgetWidth), selection: $draft.span) {
                    Text(l10n.t(.widthOneCell)).tag(1)
                    Text(l10n.t(.widthTwoCells)).tag(2)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 126)
                Spacer()
                if span == 1 {
                    Text(zh ? "多周期" : "Periods")
                    Picker(zh ? "多周期" : "Periods", selection: $draft.preferences.stackedPeriods) {
                        Text(zh ? "合并" : "Combined").tag(false)
                        Text(zh ? "上下排列" : "Stacked").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                } else {
                    Text(zh ? "按来源顺序，两两并排" : "Pair sources in list order")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
            }
            if !grid.placements.isEmpty { layoutPreview(grid) }
            HStack {
                Text(zh ? "本屏布局" : "Display layout")
                Spacer()
                Text(zh ? "\(grid.columns) 列 × \(grid.rows) 行" : "\(grid.columns) × \(grid.rows)")
                if !sources.isEmpty {
                    Text("·")
                    Text(zh ? "共 \(pages) 页" : "\(pages) \(pages == 1 ? "page" : "pages")")
                }
            }
            .foregroundStyle(.secondary)
            .font(.callout)
        } footer: {
            if grid.columns < draft.span && !sources.isEmpty {
                Text(zh ? "当前网格只有一列，将按一格显示。" : "This grid has one column, so the widget will use one cell.")
            } else if span == 2 && !sources.count.isMultiple(of: 2) {
                Text(zh ? "末页只有一个来源时，优先并排显示两个周期。只有一个周期且已知重置时间时，右侧显示倒计时。"
                        : "A source on its own shows two periods side by side, or a countdown if its only period has a reset time.")
            } else if span == 1 && draft.preferences.stackedPeriods {
                Text(zh ? "高度不足时，各周期会合并显示。" : "Periods share one dial when height is limited.")
            }
        }
    }

    /// 复用仪表盘的实际落位。预览只显示组件名称，不读取或复制任何额度。
    private func layoutPreview(_ grid: GridLayout) -> some View {
        GeometryReader { geo in
            let width = geo.size.width / CGFloat(grid.columns)
            ForEach(grid.placements) { placement in
                let widget = WidgetRegistry.descriptor(placement.widget)
                let active = placement.widget == .aiQuota
                let title = widget.title(l10n, narrow: true)
                Text(width < 78 && !zh && !active ? widget.codeDial : title)
                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(active ? Color.accentColor : Color.secondary)
                    .frame(width: width * CGFloat(placement.span) - 4, height: 23)
                    .background(active ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 5))
                    .position(x: width * (CGFloat(placement.column) + CGFloat(placement.span) / 2),
                              y: CGFloat(placement.row) * 27 + 13.5)
            }
        }
        .frame(height: CGFloat((grid.placements.last?.row ?? 0) + 1) * 27)
    }

    private func sourceSection(_ grid: GridLayout?) -> some View {
        let perPage = grid.map { QuotaSpread.sourcesPerPage(span: effectiveSpan($0)) }
        return Section {
            HStack {
                Button { draft.search = ""; draft.choosingSources = true } label: {
                    Label(zh ? "选择来源…" : "Select sources…", systemImage: "plus")
                }
                Spacer()
                if !draft.pending.isEmpty {
                    Text(zh ? "还有 \(draft.pending.count) 个来源待连接" : "Pending connections: \(draft.pending.count)")
                        .foregroundStyle(.secondary)
                } else if sources.count > 1 {
                    Text(zh ? "拖动来源调整顺序" : "Drag sources to reorder")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
            }
            .popover(isPresented: $draft.choosingSources) {
                QuotaSourcePicker(draft: draft)
            }
            if !sources.isEmpty {
                List {
                    ForEach(sources) { source in
                        if let index = sources.firstIndex(of: source) {
                            sourceRow(source, index: index, perPage: perPage)
                                .moveDisabled(sources.count < 2)
                        }
                    }
                    .onMove(perform: draft.move(fromOffsets:toOffset:))
                    .deleteDisabled(true)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(height: CGFloat(min(8, sources.count)) * 48)
            }
        } header: {
            Text(zh ? "来源与顺序" : "Sources and order")
        } footer: {
            VStack(alignment: .leading, spacing: 3) {
                Text(zh ? "日常和离席模式下的所有屏幕共用来源、顺序、周期和刷新设置。移除来源会同时影响两种模式。"
                        : "Daily and Away share sources, order, periods and refresh settings across displays. Removing a source affects both modes.")
                if sources.contains(.kimi) {
                    Text(zh ? "Kimi 的「全部额度」会显示账号提供的 5 小时、月度总额和月度代码。"
                            : "Kimi’s “All periods” shows 5-hour, monthly total and monthly code quotas when available.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sourceRow(_ source: QuotaSource, index: Int, perPage: Int?) -> some View {
        let name = sourceName(source)
        let pending = draft.preferences.access(source) == .unconfigured
        return HStack(spacing: 10) {
            HStack(spacing: 10) {
                if sources.count > 1 {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    if let perPage {
                        let number = index / perPage + 1
                        Text(zh ? "第 \(number) 页" : "Page \(number)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).lineLimit(1)
                    status(source).font(.caption)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityActions { moveActions(source, index: index) }
            .contextMenu { moveActions(source, index: index) }
            sourceMetric(source)
            Button { draft.connecting = source } label: {
                Text(pending ? (zh ? "连接…" : "Connect…") : (zh ? "配置…" : "Set up…"))
                    .frame(minWidth: 58)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel((zh ? "配置 " : "Set up ") + name)
            Button { draft.select(source, enabled: false) } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(zh ? "移除 \(name)" : "Remove \(name)")
        }
        .frame(height: 40)
        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
    }

    @ViewBuilder private func moveActions(_ source: QuotaSource, index: Int) -> some View {
        if index > 0 {
            Button(zh ? "上移" : "Move Up", systemImage: "arrow.up") { draft.move(source, by: -1) }
        }
        if index + 1 < sources.count {
            Button(zh ? "下移" : "Move Down", systemImage: "arrow.down") { draft.move(source, by: 1) }
        }
    }

    private func sourceName(_ source: QuotaSource) -> String { source.displayName(zh) }

    @ViewBuilder
    private func sourceMetric(_ source: QuotaSource) -> some View {
        if let metric = source.metric(zh) {
            Text(metric).foregroundStyle(.secondary)
        } else {
            Picker(zh ? "显示周期" : "Periods", selection: Binding(
                get: { draft.preferences.periods[source] ?? .both },
                set: { draft.preferences.periods[source] = $0 }
            )) {
                if source.isArk {
                    Text(zh ? "全部额度" : "All periods").tag(QuotaPeriod.both)
                    Text(zh ? "5 小时" : "5 hours").tag(QuotaPeriod.session)
                    Text(zh ? "周额度" : "Weekly").tag(QuotaPeriod.week)
                    Text(zh ? "月额度" : "Monthly").tag(QuotaPeriod.monthly)
                } else if source == .kimi {
                    Text(zh ? "全部额度" : "All periods").tag(QuotaPeriod.both)
                    Text(zh ? "5 小时" : "5 hours").tag(QuotaPeriod.session)
                    Text(zh ? "月度总额和代码" : "Monthly").tag(QuotaPeriod.monthly)
                    if draft.preferences.periods[source] == .week {
                        Text(zh ? "周额度优先" : "Prefer weekly").tag(QuotaPeriod.week)
                    }
                } else {
                    Text(zh ? "5 小时和周额度" : "5 hours + week").tag(QuotaPeriod.both)
                    Text(zh ? "5 小时" : "5 hours").tag(QuotaPeriod.session)
                    Text(zh ? "周额度" : "Weekly").tag(QuotaPeriod.week)
                }
            }
            .labelsHidden()
            .frame(width: 144)
        }
    }

    private var displaySection: some View {
        Section(zh ? "显示与刷新" : "Display and refresh") {
            Picker(zh ? "自动翻页" : "Auto-page", selection: $draft.preferences.rotationSeconds) {
                Text(zh ? "关闭" : "Off").tag(0)
                ForEach(QuotaPreferences.rotationOptions, id: \.self) { value in
                    Text(zh ? "\(value) 秒" : "\(value) seconds").tag(value)
                }
            }
            Picker(zh ? "重置时间" : "Reset time", selection: $draft.preferences.countdown) {
                Text(zh ? "具体时刻" : "Local time").tag(false)
                Text(zh ? "倒计时" : "Countdown").tag(true)
            }
            Picker(zh ? "额度查询间隔" : "Quota refresh interval", selection: $draft.preferences.refreshMinutes) {
                ForEach(QuotaPreferences.refreshOptions, id: \.self) { value in
                    Text(zh ? "\(value) 分钟" : (value == 1 ? "1 minute" : "\(value) minutes")).tag(value)
                }
            }
            if target != nil {
                Text(zh ? "点击组件左半边看上一页，右半边看下一页。翻页使用缓存，获取最新额度请点「立即刷新」。"
                        : "Click the left half to go back or the right half to go forward. Paging uses cached data. Choose Refresh Now to update it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Toggle(zh ? "在本屏隐藏金额" : "Hide amounts on this display", isOn: $draft.preferences.hideMoney)
            }
        }
    }

    @ViewBuilder private func status(_ source: QuotaSource) -> some View {
        if draft.verified.contains(source) {
            Label(zh ? "已验证" : "Verified", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        } else if source == .claude {
            if draft.preferences.access(source) == .direct {
                Text(zh ? "状态栏同步" : "Status line sync").foregroundStyle(.secondary)
            } else {
                Text(zh ? "待启用同步" : "Set up sync").foregroundStyle(.orange)
            }
        } else {
            switch draft.preferences.access(source) {
            case .unconfigured:
                Text(source.needsKey ? (zh ? "待填写密钥" : "Key required") : (zh ? "待连接账号" : "Connect account"))
                    .foregroundStyle(.orange)
            case .direct:
                Text(source.needsKey ? (source == .huggingface ? "Access Token" : "API Key") : (zh ? "账号直连" : "Direct account"))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func actions(refreshVisible: Bool) -> some View {
        HStack {
            if let pending = draft.pending.first {
                Button(zh ? "连接下一个来源…" : "Connect next source…") { draft.connecting = pending }
            } else if enabled && refreshVisible && !sources.isEmpty && draft.preferences == original.quota {
                Button(zh ? "立即刷新" : "Refresh now") {
                    guard target?.isCurrent(draft.identity) == true else { return }
                    NotificationCenter.default.post(name: .quotaRefreshRequested, object: nil)
                }
            }
            Spacer()
            Button(zh ? "取消" : "Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(saveTitle) {
                if let target, !target.isCurrent(draft.identity) { return }
                draft.saveSelection()
                QuotaRefreshCache.dashboard.removeDisconnected(preferences: draft.preferences)
                if let target {
                    ProfileStoreModel.shared.update(for: target.screen.displayID) { draft.apply(to: &$0, layout: layout) }
                } else {
                    ProfileStoreModel.shared.quotaConnectionsChanged()
                }
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled((target != nil && !enabled && sources.isEmpty) || !draft.pending.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var saveTitle: String {
        if target == nil { return zh ? "保存共用设置" : "Save Shared Settings" }
        if !enabled { return zh ? "保存并启用" : "Save and enable" }
        if sources.isEmpty { return zh ? "保存并停用" : "Save and disable" }
        return zh ? "保存" : "Save"
    }
}
