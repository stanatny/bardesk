import AppKit
import SwiftUI

/// 版本信息集中在独立窗口，菜单中的检查更新入口保持简洁。
struct AboutView: View {
  @ObservedObject private var settings = AppSettings.shared

  private var table: L10nTable { L10nTable(lang: settings.resolvedLanguage) }
  private var version: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
      ?? ProcessInfo.processInfo.environment["BARDESK_APP_VERSION"] ?? "Development"
  }

  var body: some View {
    VStack(spacing: 12) {
      Image(nsImage: NSApp.applicationIconImage)
        .resizable()
        .frame(width: 72, height: 72)
      Text("bardesk")
        .font(.system(size: 26, weight: .semibold))
      Text(table.t(.aboutDescription))
        .foregroundColor(.secondary)
      Text(table.f(.aboutVersion, version))
        .font(.callout.monospacedDigit())
        .textSelection(.enabled)
      if let revision = Bundle.main.infoDictionary?["BardeskSourceRevision"] as? String {
        Text(table.f(.aboutBuild, revision))
          .font(.caption.monospaced())
          .foregroundColor(.secondary)
          .textSelection(.enabled)
      }
      Text("MIT License")
        .font(.caption)
        .foregroundColor(.secondary)
      Link(table.t(.aboutProject), destination: URL(string: "https://github.com/stanatny/bardesk")!)
    }
    .padding(28)
    .frame(width: 380, height: 350)
  }
}
