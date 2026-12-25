import AppKit
import SwiftUI

/// 设置页和更新窗口共享同一偏好，自动检查的开关独立生效。
struct AlphaUpdatesToggle: View {
    @ObservedObject var updater: ReleaseUpdater
    let l10n: L10nTable

    var body: some View {
        Toggle(isOn: Binding(
            get: { updater.includeAlphaUpdates },
            set: { updater.setIncludeAlphaUpdates($0) }
        )) {
            VStack(alignment: .leading, spacing: 3) {
                Text(l10n.t(.includeAlphaUpdates))
                Text(l10n.t(.includeAlphaHint))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabled(!UpdateState.acceptsCheckResult(in: updater.state))
    }
}

/// 更新窗口：手动检查立即展示状态；下载和安装必须由用户确认。全程不发系统通知。
struct UpdateWindowView: View {
    @ObservedObject var updater: ReleaseUpdater
    @ObservedObject private var settings = AppSettings.shared
    let onInstall: () -> Void
    let onLater: () -> Void

    private var l10n: L10nTable { L10nTable(lang: settings.resolvedLanguage) }
    private var channel: UpdateChannel? { updater.currentVersion.flatMap { UpdateChannel(version: $0) } }

    /// 当前仍是 Alpha，目标为正式版时明确告知升级后的通道变化。
    private var promotesAlphaToStable: Bool {
        guard channel == .alpha, let version = updater.displayedUpdate.flatMap({ SemVer($0.version) }) else { return false }
        return UpdateChannel(version: version) == .stable
    }

    private var releaseNotesText: String {
        guard let notes = updater.displayedUpdate?.notes, !notes.isEmpty else { return l10n.t(.updateNotesEmpty) }
        return notes
    }

    private var channelText: String {
        guard channel != nil else { return l10n.t(.updateChannelUnknown) }
        return l10n.t(updater.includeAlphaUpdates ? .updateChannelAlpha : .updateChannelStable)
    }

    private var installPrompt: String {
        if promotesAlphaToStable {
            return l10n.t(updater.alphaPreference == true ? .updateKeepAlphaPrompt : .updateInstallStablePrompt)
        }
        if let version = updater.displayedUpdate.flatMap({ SemVer($0.version) }), version.isPreRelease {
            return l10n.t(.updateInstallAlphaPrompt)
        }
        return l10n.t(.updateInstallPrompt)
    }

    private var showsReleaseNotes: Bool {
        switch updater.state {
        case .available, .needsInstallableLocation, .downloading, .verifying, .installing: return true
        default: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            Divider()
            if showsReleaseNotes {
                Text(l10n.t(.releaseNotes))
                    .font(.subheadline.weight(.semibold))
                notes
                statusArea
            } else {
                resultArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let checkFailure = updater.lastCheckFailure, updater.state.available != nil {
                Label(UpdateFailure.text(checkFailure.failure, detail: checkFailure.message, table: l10n), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            AlphaUpdatesToggle(updater: updater, l10n: l10n)
                .toggleStyle(.checkbox)
            HStack {
                Spacer()
                buttons
            }
        }
        .padding(24)
        .frame(width: 540, height: 500)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 3) {
                Text(l10n.t(.updateWindowTitle))
                    .font(.title3.weight(.semibold))
                if showsReleaseNotes, let update = updater.displayedUpdate {
                    Text(l10n.f(promotesAlphaToStable ? .updateFoundStableFormat : .updateFoundFormat, "v\(update.version)"))
                        .font(.callout)
                }
                if let current = updater.currentVersion {
                    Text(l10n.f(.updateCurrentVersion, "v\(current)"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Text(channelText)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
    }

    /// 更新内容只在确有候选版本时展示；检查中、无更新和失败都有独立结果画面。
    private var notes: some View {
        ScrollView {
            Text(releaseNotesText)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var resultArea: some View {
        switch updater.state {
        case .checking:
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text(l10n.t(.checkingUpdate))
                    .font(.title3.weight(.semibold))
            }
        case .upToDate:
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundColor(.green)
                    .accessibilityHidden(true)
                Text(l10n.t(.updateLatestTitle))
                    .font(.title3.weight(.semibold))
                Text(l10n.t(updater.includeAlphaUpdates ? .updateLatestAlpha : .updateLatestStable))
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
        case .failed(let failure, let detail):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40))
                    .foregroundColor(.orange)
                    .accessibilityHidden(true)
                Text(l10n.t(.updateErrorTitle))
                    .font(.title3.weight(.semibold))
                Text(UpdateFailure.text(failure, detail: detail, table: l10n))
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .idle:
            Text(l10n.t(.updateSection)).font(.title3.weight(.semibold))
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var statusArea: some View {
        switch updater.state {
        case .available:
            Text(installPrompt)
                .font(.callout)
                .foregroundColor(.secondary)
        case .needsInstallableLocation:
            Label(l10n.t(.updateReadOnlyHint), systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
        case .downloading(let received, let total):
            ProgressView(value: Double(received), total: Double(max(total, 1)))
            Text(l10n.f(.updateStageDownloading, "\(Int(Double(received) / Double(max(total, 1)) * 100))% · \(l10n.f(.updateSizeFormat, Double(received) / 1_048_576)) / \(l10n.f(.updateSizeFormat, Double(total) / 1_048_576))"))
                .font(.caption)
                .foregroundColor(.secondary)
        case .verifying:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(l10n.t(.updateStageVerifying)).font(.callout)
            }
        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(l10n.t(.updateStageInstalling)).font(.callout)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch updater.state {
        case .available:
            if updater.lastCheckFailure != nil {
                Button(l10n.t(.updateRetry)) { updater.checkNow() }
            }
            Button(l10n.t(.updateLater), action: onLater)
                .keyboardShortcut(.cancelAction)
            Button(l10n.t(.updateDownloadAndInstall), action: onInstall)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        case .failed:
            closeButton
            Button(l10n.t(.updateRetry)) { updater.checkNow() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        case .idle:
            closeButton
            Button(l10n.t(.checkNow)) { updater.checkNow() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        case .needsInstallableLocation, .checking:
            closeButton
        case .upToDate:
            closeButton.keyboardShortcut(.defaultAction)
        case .downloading, .verifying, .installing:
            EmptyView()
        }
    }

    private var closeButton: some View {
        Button(l10n.t(.updateClose), action: onLater)
            .keyboardShortcut(.cancelAction)
    }
}

extension UpdateFailure {
    /// 界面上的失败说明：常见原因有本地化文案，其余显示原始细节
    static func text(_ failure: UpdateFailure, detail: String, table: L10nTable) -> String {
        switch failure {
        case .checksumMismatch, .missingChecksum: return table.t(.updateFailChecksum)
        case .badArchive: return table.t(.updateFailArchive)
        case .invalidBundle: return table.t(.updateFailBundle)
        case .versionMismatch: return table.t(.updateFailVersion)
        case .signatureInvalid: return table.t(.updateFailSignature)
        case .noCompatibleAsset: return table.t(.updateFailNoAsset)
        case .accessDenied: return table.t(.updateFailAccessDenied)
        case .rateLimited:
            if let seconds = Double(detail), seconds.isFinite, seconds > 0 {
                return table.f(.updateFailRateLimitedRetry, String(Int(ceil(min(seconds, 86_400) / 60))))
            }
            return table.t(.updateFailRateLimited)
        case .network: return table.f(.updateFailNetwork, detail)
        case .badResponse, .notWritable, .installer: return table.f(.updateFailGeneric, detail)
        }
    }
}
