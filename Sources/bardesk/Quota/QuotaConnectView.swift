import SwiftUI

struct QuotaConnectView: View {
    @Environment(\.l10n) private var l10n
    @StateObject private var setup: QuotaSetup
    @ObservedObject var draft: QuotaDraft
    let source: QuotaSource

    init(source: QuotaSource, draft: QuotaDraft) {
        self.source = source
        self.draft = draft
        _setup = StateObject(wrappedValue: QuotaSetup(source: source))
    }

    private var zh: Bool { l10n.lang == .zhHans }
    private var name: String { source.displayName(zh) }
    private var tool: String {
        switch source {
        case .traeX: return "TraeX CLI"
        case .codex: return "Codex CLI"
        case .kimi: return "Kimi Code CLI"
        case .copilot: return "GitHub Copilot CLI"
        case .tencent, .tencentHY: return "TCCLI"
        case .arkCoding, .arkAgent: return "arkcli"
        default: return "Antigravity CLI"
        }
    }
    private var ready: Bool {
        setup.verified || (source == .claude && draft.preferences.access(.claude) == .direct)
    }
    private var keyName: String { source == .huggingface ? "Access Token" : "API Key" }

    private var verifiedMessage: String {
        if source.needsKey && setup.hasInput {
            return zh ? "已用原密钥读到额度，输入的密钥未保存" : "Saved key verified. New input not saved."
        }
        return zh ? "已读到额度，返回后保存设置" : "Verified. Save your settings next."
    }

    private func failureMessage(_ issue: QuotaIssue) -> String {
        switch setup.keyFailure {
        case .save: return zh ? "额度查询成功，但无法确认钥匙串能保存并读取新密钥。" : "Quota verified, but the key couldn’t be saved and read back."
        case .read: return zh ? "无法读取已存密钥。请确认钥匙串已解锁并允许访问。" : "Can’t read the saved key. Unlock Keychain and allow access."
        case .remove: return zh ? "未能从钥匙串删除密钥。" : "Couldn’t delete the key from Keychain."
        case nil: return issue.message(zh)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if source == .claude {
                    ClaudeConnectSection(setup: setup, draft: draft)
                } else {
                    if source.needsKey { keySection } else { accountSection }
                    Section {
                        HStack {
                            if setup.busy {
                                ProgressView().controlSize(.small)
                                Text(zh ? "正在处理…" : "Working…")
                            } else if let issue = setup.issue {
                                Label(failureMessage(issue), systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else if setup.verified {
                                Label(verifiedMessage, systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            } else if setup.removed {
                                Text(zh ? "已从本机钥匙串中移除" : "Removed from Keychain")
                            } else if setup.launched {
                                Text(zh ? "完成登录后，点击测试连接" : "Test the connection once signed in")
                            } else if !source.needsKey && setup.executable == nil {
                                Text(zh ? "先选择 \(tool) 的位置" : "Locate \(tool) first").foregroundStyle(.secondary)
                            } else {
                                Text(zh ? "测试时只查询当前来源" : "Test only this source").foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(source.needsKey && (setup.hasInput || !setup.canTryStoredKey) ? (zh ? "验证并保存密钥" : "Verify and save key")
                                   : (zh ? "测试连接" : "Test connection")) {
                                Task { await setup.verify(draft) }
                            }
                            .buttonStyle(.borderedProminent)
                            .fixedSize()
                            .disabled(!setup.canTest)
                        }
                        if setup.canSaveSeparately {
                            HStack {
                                Text(zh ? "另存后，所有屏幕将使用新条目。原条目会保留。"
                                        : "All displays will use the new entry. The old entry will be kept.")
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Button(zh ? "验证并另存为新条目" : "Verify and save separately") {
                                    Task { await setup.saveSeparately(draft) }
                                }
                                .fixedSize()
                            }
                        }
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
                if ready, let next = draft.pending.first {
                    Button(zh ? "连接下一个来源" : "Connect next source") { draft.connecting = next }
                        .keyboardShortcut(.defaultAction)
                } else if ready {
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
        .alert(zh ? "删除 \(name) 的本机密钥？" : "Delete the local \(name) key?",
               isPresented: $setup.confirmRemoval) {
            Button(zh ? "删除" : "Delete", role: .destructive) { Task { await setup.remove(draft) } }
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
        } message: {
            Text(zh ? "所有使用此密钥的屏幕都将停止直连。删除立即生效，不会注销服务商的密钥。"
                    : "This stops direct queries on all displays using this key immediately. The provider key stays active.")
        }
    }

    private func connectionHeader(_ method: String, icon: String) -> some View {
        HStack {
            Text(name).font(.title2.bold())
            Spacer()
            Label(method, systemImage: icon).foregroundStyle(.secondary)
        }
    }

    private var accountSection: some View {
        let found = setup.executable != nil
        let command = source.command ?? ""
        return Section {
            HStack {
                Label(found ? (zh ? "已找到 \(tool)" : "\(tool) found") : (zh ? "未找到 \(tool)" : "\(tool) not found"),
                      systemImage: "terminal")
                Spacer()
                if setup.custom != nil {
                    Button(zh ? "恢复自动查找" : "Use automatic") { setup.choose(nil) }
                }
                Button(zh ? "重新检测" : "Check again") { Task { await setup.inspect() } }
                Button(zh ? "选择位置…" : "Locate…") { pickCLI(command) }
            }
            if let location = setup.executable ?? setup.custom {
                Text((location.path as NSString).abbreviatingWithTildeInPath)
                    .font(.callout.monospaced()).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if source == .copilot {
                Text(zh ? "查询个人 Premium 月度剩余额度。请安装支持额度查询的新版 Copilot CLI。" : "Check your monthly Premium allowance with an up-to-date Copilot CLI.")
            } else if source.isTrae {
                Text(zh ? "只读取员工账号的 Agent Plan，基础额度与补充余额分别显示。"
                        : "Read an employee Agent Plan, keeping the base allowance separate from the add-on balance.")
                Text(zh ? "请使用支持额度查询的 TraeX。默认只读复用已登录的员工账号；从浮屏发起的新登录单独保存，不切换日常命令行工具的账号。"
                        : "Use TraeX with quota support. Your existing employee sign-in is read-only. New sign-ins from bardesk are stored separately and do not switch your regular CLI account.")
                    .foregroundStyle(.secondary)
            } else if source.isArk {
                Text(zh ? "只查询所选个人套餐。请使用支持 usage plan 的 arkcli，或在终端完成火山方舟登录。" : "Only the selected personal plan is queried. Use arkcli with usage plan support and sign in first.")
            }
            if source.isTencent {
                Text(zh ? "使用本机 tccli 的默认配置。需有读取个人套餐详情的权限，地域可选广州、新加坡或硅谷。请勿在浮屏输入云密钥。"
                        : "Use a default tccli profile with personal plan read access in Guangzhou, Singapore or Silicon Valley. Keep cloud credentials in tccli.")
                    .fixedSize(horizontal: false, vertical: true)
                Link(zh ? "查看安装和配置说明 ↗" : "Setup guide ↗", destination: source.setupURL)
            } else if found {
                HStack {
                    Text(zh ? "已登录可直接测试。首次使用请先在终端登录。" : "Already signed in? Test below. Otherwise sign in via Terminal.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(zh ? "打开终端登录" : "Sign in via Terminal") { Task { await setup.login() } }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(zh ? "已安装？在终端运行下面的命令，复制返回的路径。" : "Already installed? Run this in Terminal and copy the path.")
                    Text("command -v \(command)").font(.body.monospaced()).textSelection(.enabled)
                    Text(zh ? "点「选择位置」，按 ⇧⌘G 粘贴路径，选择文件或所在文件夹。" : "Click Locate, press ⇧⌘G and paste the path. Select the file or its folder.")
                }
                Link(zh ? "还没安装？查看官方安装说明 ↗" : "Not installed? See the official guide ↗", destination: source.setupURL)
            }
        } header: {
            connectionHeader(zh ? "账号直连" : "Direct account", icon: "person.crop.circle")
        } footer: {
            Text(zh ? "\(source == .codex ? "请用 ChatGPT 账号登录，无需 API Key。" : "直连使用官方命令行工具，无需 API Key。")测试成功后，本机所有屏幕共用该工具位置。"
                    : "\(source == .codex ? "Use ChatGPT sign-in. " : "")No API key required. After a successful test, all displays on this Mac use this CLI location.")
        }
    }

    private func pickCLI(_ command: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = true
        panel.resolvesAliases = false
        panel.directoryURL = setup.executable?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
        panel.prompt = zh ? "选择" : "Select"
        panel.message = zh ? "只选择可信的 \(command) 文件或所在文件夹。登录或测试时会运行该程序。"
                           : "Select a trusted \(command) executable or its folder. Signing in or testing runs this program."
        // 设置页可能在置顶的浮屏上，跟随当前配置窗口展示，避免系统面板被挡住。
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { result in
                if result == .OK, let url = panel.url { setup.choose(url) }
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            setup.choose(url)
        }
    }

    private var keyHint: String {
        switch source {
        case .minimax:
            return zh ? "请填写中国站的 M Plan 订阅密钥，仅发送至 api.minimax.cn。普通按量密钥不适用。"
                      : "Use an M Plan key from China, sent only to api.minimax.cn. Pay-as-you-go keys are not supported."
        case .minimaxGlobal:
            return zh ? "请填写国际站的 M Plan 订阅密钥，仅发送至 api.minimax.io。普通按量密钥不适用。"
                      : "Use a global M Plan key, sent only to api.minimax.io. Pay-as-you-go keys are not supported."
        case .zai: return zh ? "使用 Z.ai 国际站 GLM Coding Plan 密钥，仅发送到 api.z.ai。" : "Use a global GLM Coding Plan key for api.z.ai."
        case .moonshot: return zh ? "使用 Moonshot 中国站 API Key 查询人民币余额，独立于 Kimi Code。" : "Check your Moonshot China API balance in CNY, separate from Kimi Code."
        case .moonshotGlobal: return zh ? "使用 Moonshot 国际站 API Key 查询美元余额，独立于 Kimi Code。" : "Check your Moonshot global API balance in USD, separate from Kimi Code."
        case .mimoPlan: return zh ? "使用小米 MiMo 中国站的 tp- 套餐密钥查询本期积分及到期时间。" : "Use a MiMo China Token Plan key (tp-) for credits and the period end."
        case .mimo: return zh ? "使用小米 MiMo 的 sk- 密钥。可用余额含可用授信，已扣除冻结金额。" : "Use a MiMo API key (sk-). The balance includes available credit and excludes frozen funds."
        case .vercel: return zh ? "使用 AI Gateway 密钥查询团队的美元余额，不包含 Token Pass。" : "Use an AI Gateway key to check the team balance in USD, excluding Token Pass."
        case .tavily: return zh ? "使用 Tavily API Key 查询账户套餐剩余积分，不含按量付费。" : "Check your Tavily account’s remaining plan credits, excluding pay-as-you-go."
        case .elevenlabs: return zh ? "使用有用户信息读取权限的密钥，查询本期字符额度。" : "Use an ElevenLabs key with user read access for remaining characters."
        case .openrouterBudget: return zh ? "使用已设置消费上限的普通 API Key。只显示该密钥的剩余预算，账户余额请到官网查看。" : "Use a capped key for its remaining budget. See OpenRouter for the account balance."
        case .zhipu: return zh ? "使用智谱国内版个人 Coding Plan 的 API Key 查询订阅额度。" : "Use a mainland China GLM personal Coding Plan key."
        case .deepseek: return zh ? "使用 DeepSeek 开放平台的 API Key 查询账户余额。" : "Use a DeepSeek platform API key to check your balance."
        case .openrouter: return zh ? "使用普通 API Key 查询免费模型的每日剩余次数。" : "Use a regular API key for daily free model requests."
        case .huggingface: return zh ? "使用个人访问令牌查询 ZeroGPU 剩余秒数。" : "Use a personal access token for ZeroGPU seconds left."
        default: return ""
        }
    }

    private var keyPrompt: String {
        if setup.saved { return zh ? "留空使用已保存的密钥" : "Leave blank to use saved key" }
        if setup.canTryStoredKey {
            return zh ? "留空，点「测试连接」请求钥匙串访问" : "Leave blank and click Test connection to request Keychain access"
        }
        return zh ? "粘贴密钥原文，无需 Bearer 前缀" : "Paste the key without the Bearer prefix"
    }

    private var keySection: some View {
        Section {
            HStack {
                Text(keyHint).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Link(zh ? "前往官网获取 ↗" : "Get a key ↗", destination: source.setupURL)
            }
            SecureField(keyName, text: $setup.key, prompt: Text(keyPrompt))
                .textFieldStyle(.roundedBorder)
            if setup.saved || (setup.canTryStoredKey && setup.hasInput) {
                HStack {
                    if setup.saved {
                        Label(zh ? "钥匙串中已有密钥" : "Key on file", systemImage: "key.fill")
                    }
                    Spacer()
                    if setup.hasInput {
                        Button(zh ? "测试已存密钥" : "Test saved key") {
                            Task { await setup.verify(draft, usingStoredKey: true) }
                        }
                        .help(zh ? "只使用钥匙串里的密钥，保留当前输入" : "Use only the saved key and keep your input.")
                    }
                    if setup.saved {
                        Button(zh ? "删除密钥…" : "Delete key…", role: .destructive) { setup.confirmRemoval = true }
                    }
                }
            }
        } header: {
            connectionHeader(keyName, icon: "key")
        } footer: {
            Text(zh ? "密钥仅发送给 \(source.title)。验证并保存后，各屏幕共用本机钥匙串中的密钥。移除来源不会删除密钥。"
                    : "Only \(source.title) receives the key. Saved keys are shared across displays on this Mac. Removing a source keeps its key.")
        }
    }
}
