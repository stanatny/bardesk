import AppKit
import SwiftUI

/// 更新窗口：新版本号、更新内容、下载进度与安装状态。全程不发系统通知。
struct UpdateWindowView: View {
    @ObservedObject var updater: ReleaseUpdater
    @ObservedObject private var settings = AppSettings.shared
    let onInstall: () -> Void
    let onLater: () -> Void

    @Environment(\.l10n) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            Text(l10n.t(.releaseNotes))
                .font(.subheadline.weight(.semibold))
            notes
            statusArea
            Divider()
            HStack {
                Spacer()
                buttons
            }
        }
        .padding(20)
        .frame(width: 540, height: 500)
        // 语言切换即时刷新窗口内的文字
        .environment(\.l10n, L10nTable(lang: settings.resolvedLanguage))
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.t(.updateWindowTitle))
                    .font(.title3.weight(.semibold))
                if let update = updater.state.available {
                    Text(l10n.f(.updateVersionFormat, "v\(update.version)"))
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                if let current = updater.currentVersion {
                    Text(l10n.f(.updateCurrentVersion, "v\(current)"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
        }
    }

    /// 更新内容（Release Notes）；太长时在框内滚动
    private var notes: some View {
        ScrollView {
            Text(updater.state.available?.notes ?? "")
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var statusArea: some View {
        switch updater.state {
        case .available:
            EmptyView()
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
        case .failed(let failure, let detail):
            Label(UpdateFailure.text(failure, detail: detail, table: l10n), systemImage: "xmark.octagon.fill")
                .font(.callout)
                .foregroundColor(.red)
                .fixedSize(horizontal: false, vertical: true)
        case .idle, .checking, .upToDate:
            EmptyView()
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch updater.state {
        case .available:
            Button(l10n.t(.updateLater), action: onLater)
                .keyboardShortcut(.cancelAction)
            Button(l10n.t(.updateDownloadAndInstall), action: onInstall)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        case .needsInstallableLocation, .failed:
            Button(l10n.t(.updateLater), action: onLater)
                .keyboardShortcut(.cancelAction)
        case .downloading, .verifying, .installing:
            EmptyView()
        case .idle, .checking, .upToDate:
            Button(l10n.t(.updateLater), action: onLater)
        }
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
        case .network: return table.f(.updateFailNetwork, detail)
        case .badResponse, .notWritable, .installer: return table.f(.updateFailGeneric, detail)
        }
    }
}
