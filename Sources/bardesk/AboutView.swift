import AppKit
import SwiftUI

/// 关于页集中展示应用身份、开发者和版本，内容随界面语言即时刷新。
struct AboutView: View {
  @ObservedObject private var settings = AppSettings.shared

  private var table: L10nTable { L10nTable(lang: settings.resolvedLanguage) }
  private var version: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
      ?? ProcessInfo.processInfo.environment["BARDESK_APP_VERSION"] ?? "Development"
  }
  private var revision: String? {
    Bundle.main.infoDictionary?["BardeskSourceRevision"] as? String
  }

  /// 直接读取随包分发的图标，命令行调试时也不会显示终端或通用应用图标。
  private var appIcon: NSImage {
    if let url = Resources.url(forResource: "AppIcon", withExtension: "icns"),
      let image = NSImage(contentsOf: url)
    {
      return image
    }
    return NSApp.applicationIconImage
  }

  var body: some View {
    VStack(spacing: 0) {
      Image(nsImage: appIcon)
        .resizable()
        .interpolation(.high)
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
      Text("bardesk")
        .font(.system(size: 24, weight: .semibold))
        .padding(.top, 12)
      Text(table.t(.aboutDescription))
        .font(.system(size: 12))
        .foregroundColor(.secondary)
        .padding(.top, 6)

      VStack(spacing: 5) {
        Text(table.f(.aboutDeveloper, "Stan Shan"))
          .font(.system(size: 12))
          .foregroundColor(.secondary)
        Text(table.f(.aboutVersion, version))
          .font(.system(size: 12).monospacedDigit())
          .textSelection(.enabled)
        if let revision {
          Text(table.f(.aboutBuild, revision))
            .font(.system(size: 11).monospaced())
            .foregroundColor(.secondary)
            .textSelection(.enabled)
        }
      }
      .padding(.top, 18)

      Text("© Stan Shan")
        .font(.system(size: 12))
        .foregroundColor(.secondary)
        .padding(.top, 20)
      Link(table.t(.aboutProject), destination: URL(string: "https://github.com/stanatny/bardesk")!)
        .font(.system(size: 11))
        .padding(.top, 10)
    }
    .frame(width: 380, height: 380)
  }
}
