import SwiftUI

struct QuotaConnectView: View {
    @Environment(\.l10n) private var l10n
    @StateObject private var setup: QuotaSetup
    @ObservedObject var draft: QuotaDraft
    let source: QuotaSource

    init(source: QuotaSource, draft: QuotaDraft) {
        self.source = source
        self.draft = draft
        _setup = StateObject(wrappedValue: QuotaSetup(source: source, mode: draft.preferences.access(source)))
    }

    private var zh: Bool { l10n.lang == .zhHans }
    private var name: String { source.subtitle == "AI" ? source.title : source.title + " · " + source.subtitle }
    private var tool: String {
        switch source {
        case .codex: return "Codex CLI"
        case .kimi: return "Kimi Code CLI"
        default: return "Antigravity CLI"
        }
    }
    private var keyName: String { source == .huggingface ? "Access Token" : "API Key" }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker(zh ? "连接方式" : "Connect with", selection: $setup.mode) {
                        Text(source.needsKey ? (zh ? "直连 · 密钥" : "Direct · key") : (zh ? "直连 · 账号" : "Direct · account"))
                            .tag(QuotaAccess.direct)
                        Text(zh ? "辅助工具" : "Local helper").tag(QuotaAccess.helper)
                        Text(zh ? "本地快照" : "Snapshot").tag(QuotaAccess.snapshot)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(name).font(.title2.bold())
                } footer: {
                    if setup.mode != .direct {
                        Text(source.needsKey ? (zh ? "要在浮屏里填写密钥，请选「直连 · 密钥」。" : "Choose Direct to enter your key here.")
                             : (zh ? "要使用官方账号登录，请选「直连 · 账号」。" : "Choose Direct to sign in with your account."))
                    }
                }
                switch setup.mode {
                case .direct:
                    if source.needsKey { keySection } else { accountSection }
                case .helper:
                    Section(zh ? "高级 · 本机辅助工具" : "Advanced · local helper") {
                        Text(zh ? "仅适用于已安装并配置 ai-account-usage 的用户。测试时会运行此工具联网查询该来源。"
                                : "Requires a configured ai-account-usage installation. Testing runs the helper to query this service.")
                        if !QuotaConnection.helperInstalled {
                            Label(QuotaIssue.helperMissing.message(zh), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                    }
                case .snapshot:
                    Section(zh ? "高级 · 离线读取" : "Advanced · offline") {
                        Text(zh ? "仅从以下文件读取该来源的额度。文件由你自己的工具更新，浮屏不会联网查询该来源。"
                                : "Reads this source from a file maintained by your own tool. No online queries for this source.")
                        Text("~/Library/Application Support/bardesk/usage.json").font(.callout.monospaced()).textSelection(.enabled)
                    }
                case .unconfigured: EmptyView()
                }
                Section {
                    HStack {
                        if setup.busy {
                            ProgressView().controlSize(.small)
                            Text(zh ? "正在处理…" : "Working…")
                        } else if let issue = setup.issue {
                            Label(issue.message(zh), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        } else if setup.verified {
                            Label(zh ? "已读到额度，返回后保存设置" : "Verified. Save your settings next.", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else if setup.removed {
                            Text(zh ? "已从本机钥匙串中移除" : "Removed from Keychain")
                        } else if setup.launched {
                            Text(zh ? "完成登录后，点击测试连接" : "Test the connection once signed in")
                        } else {
                            Text(zh ? "测试时只查询当前来源" : "Test only this source").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(setup.needsKey && (setup.hasInput || !setup.saved) ? (zh ? "验证并保存密钥" : "Verify and save key")
                               : (zh ? "测试连接" : "Test connection")) {
                            Task { await setup.verify(draft) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(setup.needsKey && !setup.hasInput && !setup.saved)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(setup.busy)
            Divider()
            HStack {
                Button(zh ? "返回来源列表" : "Back to sources") { draft.connecting = nil }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if setup.verified, let next = draft.pending.first {
                    Button(zh ? "连接下一个来源" : "Connect next source") { draft.connecting = next }
                        .keyboardShortcut(.defaultAction)
                } else if setup.verified {
                    Button(zh ? "完成" : "Done") { draft.connecting = nil }.keyboardShortcut(.defaultAction)
                }
            }
            .disabled(setup.busy)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .task { await setup.inspect() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await setup.inspect() }
        }
        .alert(zh ? "删除 \(source.title) 的本机密钥？" : "Delete the local \(source.title) key?",
               isPresented: $setup.confirmRemoval) {
            Button(zh ? "删除" : "Delete", role: .destructive) { Task { await setup.remove(draft) } }
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
        } message: {
            Text(zh ? "所有使用此密钥的屏幕都将停止直连。删除立即生效，不会注销服务商的密钥。"
                    : "This stops direct queries on all displays using this key immediately. The provider key stays active.")
        }
    }

    private var accountSection: some View {
        Section {
            HStack {
                Label(setup.installed ? (zh ? "已检测到 \(tool)" : "\(tool) found") : (zh ? "未检测到 \(tool)" : "\(tool) not found"),
                      systemImage: "terminal")
                Spacer()
                Link(zh ? "官方安装说明 ↗" : "Install guide ↗", destination: source.setupURL)
                Button(zh ? "重新检测" : "Check again") { Task { await setup.inspect() } }
            }
            HStack {
                Text(zh ? "已登录可直接测试。首次使用请先在终端完成官方登录。" : "Already signed in? Test below. Otherwise sign in via Terminal.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(zh ? "打开终端登录" : "Sign in via Terminal") { Task { await setup.login() } }
                    .disabled(!setup.installed)
            }
        } header: {
            Text(zh ? "连接订阅账号" : "Subscription account")
        } footer: {
            Text(zh ? "浮屏通过官方命令行工具查询订阅额度，无需填写 API Key。\(source == .codex ? "请使用 ChatGPT 账号登录。" : "")"
                    : "Checks your subscription using the official CLI. No API key required. \(source == .codex ? "Use ChatGPT sign-in." : "")")
        }
    }

    private var keyHint: String {
        switch source {
        case .zhipu: return zh ? "使用智谱国内版个人 Coding Plan 的 API Key 查询订阅额度。" : "Use a mainland China GLM personal Coding Plan key."
        case .deepseek: return zh ? "使用 DeepSeek 开放平台的 API Key 查询账户余额。" : "Use a DeepSeek platform API key to check your balance."
        case .openrouter: return zh ? "使用普通 API Key 查询免费模型的每日剩余次数。" : "Use a regular API key for daily free model requests."
        default: return zh ? "使用个人访问令牌查询 ZeroGPU 剩余秒数。" : "Use a personal access token for ZeroGPU seconds left."
        }
    }

    private var keySection: some View {
        Section {
            HStack {
                Text(keyHint).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Link(zh ? "前往官网获取 ↗" : "Get a key ↗", destination: source.setupURL)
            }
            SecureField(keyName, text: $setup.key,
                        prompt: Text(setup.saved ? (zh ? "留空使用已保存的密钥" : "Leave blank to use saved key")
                                     : (zh ? "粘贴密钥原文，无需 Bearer 前缀" : "Paste the key without the Bearer prefix")))
                .textFieldStyle(.roundedBorder)
            if setup.saved {
                HStack {
                    Label(zh ? "已存入本机钥匙串" : "Stored in Keychain", systemImage: "key.fill")
                    Spacer()
                    Button(zh ? "删除密钥…" : "Delete key…", role: .destructive) { setup.confirmRemoval = true }
                }
            }
        } header: {
            Text(zh ? "连接服务" : "Service credentials")
        } footer: {
            Text(zh ? "密钥仅发送给 \(source.title)。验证成功后立即存入本机钥匙串，供各屏幕共用。取消布局修改或移除来源会保留密钥。"
                    : "Only \(source.title) receives the key. Verification saves it immediately in Keychain for all displays. Cancelling layout changes or removing a source keeps the key.")
        }
    }
}
