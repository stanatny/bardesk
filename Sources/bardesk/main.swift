import AppKit

// Claude Code 在每次状态栏事件时运行此命令，不创建应用、窗口或后台查询。
if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--claude-statusline" {
    print(QuotaClaude().statusLine())
    exit(0)
}

// 纯 AppKit 入口：菜单栏常驻应用，不使用 SwiftUI 的 Settings 场景（它会自动创建一个空设置窗口）
MainActor.assumeIsolated {
    // 离屏渲染模式：BARDESK_RENDER_PNG=/path/out.png 时渲染一张指标页并退出（设计回归 / 无屏验证）
    if let path = ProcessInfo.processInfo.environment["BARDESK_RENDER_PNG"], !path.isEmpty {
        PreviewRenderer.render(to: path)
        exit(0)
    }
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
