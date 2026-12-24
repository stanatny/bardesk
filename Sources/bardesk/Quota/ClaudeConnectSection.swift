import SwiftUI

/// 订阅额度由 Claude Code 的官方状态栏推送，不能把工具已安装当成已读到额度。
struct ClaudeConnectSection: View {
    @Environment(\.l10n) private var l10n
    @ObservedObject var setup: QuotaSetup
    @ObservedObject var draft: QuotaDraft

    private var zh: Bool { l10n.lang == .zhHans }
    private var installed: Bool { setup.claudeState == .connected }
    private var allowed: Bool { draft.preferences.access(.claude) == .direct }

    var body: some View {
        Section {
            Text(zh ? "在终端使用 Claude Code 后，浮屏可显示订阅的 5 小时和周剩余额度。无需 API Key。"
                    : "See your 5-hour and weekly subscription limits after using Claude Code in Terminal. No API key required.")
            HStack {
                Text(zh ? "状态栏仅保存额度比例、重置时间和接收时间，最长保留 24 小时。"
                        : "Only percentages, reset times and receipt time are cached, for up to 24 hours.")
                    .foregroundStyle(.secondary)
                Spacer()
                Link(zh ? "官方说明 ↗" : "Official guide ↗", destination: QuotaSource.claude.setupURL)
            }
        } header: {
            HStack {
                Text("Claude Code").font(.title2.bold())
                Spacer()
                Label(zh ? "本机状态栏" : "Local status line", systemImage: "terminal")
            }
        }

        Section {
            switch setup.claudeState {
            case .none:
                ProgressView().controlSize(.small)
            case .available:
                Text(zh ? "启用后，终端底部也会显示剩余额度。设置对这台 Mac 的所有屏幕生效。"
                        : "Enabling sync also shows remaining quota in your terminal. This setting applies across displays.")
                Button(zh ? "启用状态栏同步…" : "Enable status line sync…") { setup.confirmClaude = true }
                    .buttonStyle(.borderedProminent)
            case .connected:
                Label(zh ? "已启用浮屏状态栏" : "Bardesk status line enabled", systemImage: "checkmark.circle")
                Text(zh ? "正常使用一次 Claude Code 后点「测试连接」。也可先保存，等待首次返回额度。"
                        : "Use Claude Code, then test the connection. You can also save now and wait for the first reading.")
                HStack {
                    if !allowed {
                        Button(zh ? "在本屏使用" : "Use on this display") { draft.allowStatusLine(true) }
                            .buttonStyle(.borderedProminent)
                    }
                    Spacer()
                    Button(zh ? "停用并清除读数…" : "Disable and clear readings…", role: .destructive) {
                        setup.confirmClaude = true
                    }
                }
            case .custom:
                Label(zh ? "已保留自定义状态栏" : "Custom status line preserved", systemImage: "lock")
                Text(zh ? "Claude Code 只使用一条状态栏命令。如需改用浮屏，请先备份并移除自己的 statusLine 设置，再重新检测。"
                        : "Claude Code uses one status line command. Back up and remove your statusLine setting before switching to Bardesk, then check again.")
            case .missing:
                Text(zh ? "未找到 ~/.claude 目录。请先启动 Claude Code 并登录订阅账号。"
                        : "No ~/.claude directory found. Start Claude Code and sign in with your subscription.")
                Link(zh ? "安装 Claude Code ↗" : "Install Claude Code ↗", destination: URL(string: "https://code.claude.com/docs/en/setup")!)
            case .moveApp:
                Text(zh ? "请把浮屏移入「应用程序」再打开，确保状态栏命令有固定位置。"
                        : "Move Bardesk to Applications and reopen it to give the command a stable path.")
            case .unsafe:
                Text(zh ? "无法安全更新设置。请检查 ~/.claude/settings.json 的权限和 JSON 格式。"
                        : "Cannot safely update ~/.claude/settings.json. Check its permissions and JSON format.")
            }
            if setup.claudeWriteFailed {
                Text(zh ? "操作未完成，请检查文件权限或是否有其他程序正在修改设置。"
                        : "Could not finish. Check permissions and concurrent settings changes.").foregroundStyle(.orange)
            }
            HStack {
                Button(zh ? "重新检测" : "Check again") { Task { await setup.inspect() } }
                Spacer()
                if installed {
                    if setup.verified {
                        Label(zh ? "已读到额度" : "Quota received", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if let issue = setup.issue {
                        Text(issue.message(zh)).foregroundStyle(.secondary)
                    }
                    Button(zh ? "测试连接" : "Test connection") { Task { await setup.verify(draft) } }
                }
            }
        } header: {
            Text("~/.claude/settings.json")
        } footer: {
            Text(zh ? "同步开关立即生效。取消布局修改或移除本屏来源，不会关闭终端状态栏。卸载浮屏前请在这里停用同步。"
                    : "Sync changes take effect immediately. Cancelling layout edits or removing this source keeps the status line. Disable sync here before uninstalling.")
        }
        .alert(installed ? (zh ? "停用本机的状态栏同步？" : "Disable sync on this Mac?")
                         : (zh ? "启用 Claude Code 状态栏同步？" : "Enable Claude Code status line sync?"),
               isPresented: $setup.confirmClaude) {
            Button(installed ? (zh ? "停用" : "Disable") : (zh ? "启用" : "Enable")) {
                let enable = !installed
                Task { await setup.setClaudeEnabled(enable, draft: draft) }
            }
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
        } message: {
            Text(installed
                 ? (zh ? "移除浮屏的 statusLine 设置并清除本机读数。所有屏幕都会停止接收新额度。"
                       : "Remove Bardesk’s statusLine entry and clear cached readings for all displays.")
                 : (zh ? "将向 ~/.claude/settings.json 添加 statusLine。Claude Code 会把状态栏数据交给浮屏的本地命令，浮屏只提取额度信息。"
                       : "Adds statusLine to ~/.claude/settings.json. Claude Code passes status data to a local Bardesk command that only extracts quotas."))
        }
    }
}
