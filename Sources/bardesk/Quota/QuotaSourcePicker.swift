import SwiftUI

struct QuotaSourcePicker: View {
    @Environment(\.l10n) private var l10n
    @ObservedObject var draft: QuotaDraft
    private var zh: Bool { l10n.lang == .zhHans }

    var body: some View {
        let sources = QuotaSource.allCases.filter { $0.matches(draft.search) }
        let sites = QuotaWebsite.all.filter { $0.matches(draft.search) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(zh ? "搜索服务或模型" : "Find a service or model", text: $draft.search)
                    .textFieldStyle(.plain)
                if !draft.search.isEmpty {
                    Button { draft.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel(zh ? "清除搜索" : "Clear search")
                }
            }
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(QuotaCategory.allCases, id: \.self) { category in
                        let items = sources.filter { $0.category == category }
                        if !items.isEmpty {
                            Text(category.label(zh)).font(.headline)
                            ForEach(items) { source in
                                Toggle(isOn: Binding(
                                    get: { draft.preferences.sources.contains(source) },
                                    set: { draft.select(source, enabled: $0) }
                                )) {
                                    HStack {
                                        Text(source.displayName(zh))
                                        if draft.isConnected(source) {
                                            Image(systemName: "link")
                                                .foregroundStyle(.secondary)
                                                .help(zh ? "已在本机连接" : "Connected on this Mac")
                                        }
                                        Spacer()
                                        Text(source.metric(zh) ?? (zh ? "多周期" : "Multiple periods"))
                                            .font(.callout).foregroundStyle(.secondary)
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                            Divider()
                        }
                    }
                    if !sites.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(zh ? "仅官网查询" : "Website only").font(.headline)
                            Text(zh ? "在浏览器查看用量或账单。浮屏不会读取账号或添加表盘。"
                                    : "Opens the provider’s site. No account access or dial.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(sites) { site in
                            Link(destination: site.url) {
                                HStack {
                                    Text(site.name)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                }
                            }
                        }
                    } else if sources.isEmpty {
                        Text(zh ? "没有找到相关来源" : "No matching sources").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 12)
                .padding(.vertical, 4)
            }
            .id(draft.search)
            Divider()
            HStack {
                Text(zh ? "已选择 \(draft.preferences.sources.count) 项" : "\(draft.preferences.sources.count) selected")
                    .foregroundStyle(.secondary)
                Spacer()
                Button(zh ? "完成" : "Done") {
                    draft.choosingSources = false
                    draft.connecting = draft.pending.first
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(width: 365, height: 436)
        .padding(16)
    }
}
