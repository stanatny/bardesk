import SwiftUI

/// 本屏的组件编排在完成时才提交。共用来源有自己的保存按钮，不随本屏草稿回滚。
@MainActor
final class AwayWidgetDraft: ObservableObject {
    @Published var value: AwayConfiguration
    @Published var managingQuota = false
    let metrics = MetricsService()
    let layout: LayoutMode
    private let connections: QuotaConnections

    init(_ initial: AwayConfiguration, size: CGSize, connections: QuotaConnections) {
        value = initial
        layout = initial.profile.resolveLayout(for: size)
        self.connections = connections
        metrics.usePreviewCapabilities(HardwareCapabilities(hasBattery: true))
        metrics.usePreviewSnapshot(PreviewData.snapshot(environment: [:]))
    }

    func add(_ id: WidgetID) {
        guard !value.profile.enabledWidgets.contains(id) else { return }
        value.profile.customLayout = true
        value.profile.enabledWidgets.append(id)
        if id == .battery { value.profile.forcedWidgets.insert(.battery) }
        if id == .aiQuota { syncQuota() }
    }

    func syncQuota() {
        let local = value.profile.quota
        value.profile.quota = connections.preferences(for: local)
    }

    func remove(_ id: WidgetID) {
        value.profile.disableWidget(id, layout: layout)
    }

    func move(from offsets: IndexSet, to index: Int) {
        value.profile.moveWidgets(from: offsets, to: index, layout: layout)
    }

    var result: AwayConfiguration {
        var result = value
        result.mode = result.profile.enabledWidgets.isEmpty ? .background : .widgets
        return result
    }
}

struct AwayWidgetSheet: View {
    @StateObject private var draft: AwayWidgetDraft
    @Environment(\.l10n) private var table
    @Environment(\.dismiss) private var dismiss
    private let number: Int
    private let size: CGSize
    private let save: (AwayConfiguration) -> Void

    init(configuration: AwayConfiguration, number: Int, size: CGSize, save: @escaping (AwayConfiguration) -> Void) {
        self.number = number
        self.size = size
        self.save = save
        _draft = StateObject(wrappedValue: AwayWidgetDraft(configuration, size: size,
                                                         connections: DisplayProfileStore.shared.quotaConnections))
    }

    private var zh: Bool { table.lang == .zhHans }
    private var profile: DisplayProfile { draft.value.profile }
    private var selected: [WidgetID] { profile.enabledWidgets }
    private var available: [WidgetDescriptor] { WidgetRegistry.all.filter { !selected.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Label(zh ? "显示器 \(number) · 选择组件" : "Display \(number) · Choose Widgets", systemImage: "display")
                            .font(.title2.bold())
                        Spacer()
                        Text(zh ? "离席预览 · 示例数据" : "Away preview · Sample data")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    preview
                    heading(zh ? "此屏的离席布局" : "Away layout", zh ? "拖动调整顺序 · 不影响日常布局" : "Drag to reorder · Daily layout stays the same")
                    if selected.isEmpty {
                        Text(zh ? "从下方添加组件。留空时仅显示背景。" : "Add widgets below. Leave this empty for wallpaper only.")
                            .foregroundStyle(.secondary)
                    } else {
                        List {
                            ForEach(selected) { id in row(id).moveDisabled(selected.count < 2) }
                                .onMove(perform: draft.move)
                                .deleteDisabled(true)
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .frame(height: CGFloat(min(selected.count, 5)) * 46)
                        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                    }
                    if !available.isEmpty { catalogue }
                    if selected.contains(.aiQuota) { quotaControls }
                }
                .padding(22)
            }
            Divider()
            HStack {
                Spacer()
                Button(zh ? "取消" : "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(zh ? "完成" : "Done") {
                    save(draft.result)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22).padding(.vertical, 14)
        }
        .frame(width: 640, height: min(744, max(360, (NSScreen.main?.visibleFrame.height ?? 840) - 112)))
        .sheet(isPresented: $draft.managingQuota, onDismiss: draft.syncQuota) {
            QuotaSettingsEditor()
        }
    }

    /// 使用与离席窗口相同的网格和皮肤，只传入固定示例，不启动指标采样或读取真实额度。
    private var preview: some View {
        let layout = draft.layout
        let grid = GridLayoutEngine.resolve(widgets: selected, layout: layout, columns: 0, rows: 0,
                                            spans: profile.widgetSpans, canvas: size)
        let factor = min(596 / max(1, size.width), 186 / max(1, size.height))
        return MetricsPage(
            metrics: draft.metrics, layout: layout, unit: grid.cellUnit(canvas: size, scale: 1),
            size: size, background: profile.background, skin: profile.skin, grid: grid,
            wallpaperKind: profile.wallpaperKind, dynamicWallpaper: profile.dynamicWallpaper,
            backdropDimming: profile.backgroundDimming, backdropTransition: 0, customImage: profile.customImage
        )
        .environment(\.bardeskStaticRender, true)
        .environment(\.quotaContext, sampleQuota)
        .scaleEffect(factor)
        .frame(width: size.width * factor, height: size.height * factor)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }

    private var sampleQuota: QuotaContext {
        let now = Date()
        var prefs = QuotaPreferences(sources: [.codex])
        prefs.stackedPeriods = profile.quota.stackedPeriods
        let sample = QuotaReading(source: .codex, fetchedAt: now, session: .init(percent: 78),
                                  week: .init(percent: 62))
        return QuotaContext(preferences: prefs, preview: .make(preferences: prefs, index: 0, readings: [.codex: sample], now: now))
    }

    private func heading(_ title: String, _ note: String) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Text(note).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func row(_ id: WidgetID) -> some View {
        let descriptor = WidgetRegistry.descriptor(id)
        let title = table.t(descriptor.title)
        return HStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                Image(systemName: icon(id)).foregroundStyle(Color.accentColor).frame(width: 20)
                Text(title)
                Spacer()
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityActions { moveActions(id) }
            .contextMenu { moveActions(id) }
            if id == .clock && draft.layout == .regular {
                Text(zh ? "页首时钟" : "Header clock").foregroundStyle(.secondary)
            } else {
                Picker(table.t(.widgetWidth), selection: Binding(
                    get: { profile.widgetSpans[id] ?? descriptor.defaultSpan },
                    set: { draft.value.profile.widgetSpans[id] = $0 }
                )) {
                    Text(table.t(.widthOneCell)).tag(1)
                    Text(table.t(.widthTwoCells)).tag(2)
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Button { draft.remove(id) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .accessibilityLabel(zh ? "移除\(title)" : "Remove \(title)")
        }
        .frame(height: 38)
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
    }

    @ViewBuilder private func moveActions(_ id: WidgetID) -> some View {
        if let index = selected.firstIndex(of: id) {
            if index > 0 {
                Button(zh ? "上移" : "Move Up", systemImage: "arrow.up") {
                    draft.move(from: IndexSet(integer: index), to: index - 1)
                }
            }
            if index + 1 < selected.count {
                Button(zh ? "下移" : "Move Down", systemImage: "arrow.down") {
                    draft.move(from: IndexSet(integer: index), to: index + 2)
                }
            }
        }
    }

    @ViewBuilder private var catalogue: some View {
        heading(zh ? "添加组件" : "Add widgets", zh ? "与日常模式共用组件库" : "Same library as Daily")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
            ForEach(available, id: \.id) { item in
                Button { draft.add(item.id) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: icon(item.id)).foregroundStyle(.secondary).frame(width: 18)
                        Text(item.title(table, narrow: true)).lineLimit(1).minimumScaleFactor(0.86)
                        Spacer(minLength: 0)
                        Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                    }
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(table.t(item.summary))
            }
        }
    }

    private var quotaControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(zh ? "AI 额度 · 共用设置" : "AI Quotas · Shared settings", systemImage: "link").font(.headline)
                Spacer()
                Button(zh ? "管理共用设置…" : "Manage Shared Settings…") { draft.managingQuota = true }
            }
            if profile.quota.sources.isEmpty {
                Text(zh ? "还没有查询来源，请在共用设置中选择并连接账号。" : "Select and connect a source in Shared Settings to see quotas.")
                    .foregroundStyle(.orange).font(.callout)
            } else {
                Text(zh ? "账号、来源顺序和刷新设置在两种模式下同步。从此屏移除组件不会断开连接。"
                        : "Accounts, source order and refresh settings apply to both modes. Removing this widget keeps your connections.")
                    .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Toggle(zh ? "此屏离席时隐藏金额" : "Hide amounts while away", isOn: $draft.value.profile.quota.hideMoney)
                if (profile.widgetSpans[.aiQuota] ?? WidgetRegistry.descriptor(.aiQuota).defaultSpan) == 1 {
                    Toggle(zh ? "上下排列周期" : "Stack periods", isOn: $draft.value.profile.quota.stackedPeriods)
                }
            }
            .toggleStyle(.checkbox)
        }
        .padding(12).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
    }

    private func icon(_ id: WidgetID) -> String {
        switch id {
        case .clock: "clock"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        case .gpu: "square.3.layers.3d"
        case .battery: "battery.75percent"
        case .thermalPower, .power, .thermal: "thermometer.medium"
        case .aiQuota: "sparkles"
        }
    }
}
