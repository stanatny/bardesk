enum TipTopic: String, CaseIterable, Identifiable {
    case back, all, verify, layout, quota, wall, agent

    var id: String { rawValue }
}

struct TipCopy {
    let short: String
    let title: String
    let intro: String
    let first: String
    let second: String
}

extension L10nTable {
    func tipGroup(_ group: Int) -> String {
        switch group {
        case 0: return lang == .zhHans ? "屏幕与回桌" : "Display Controls"
        case 1: return lang == .zhHans ? "布局与组件" : "Customization"
        case 2: return lang == .zhHans ? "自动化" : "Automation"
        default: return ""
        }
    }

    func tip(_ topic: TipTopic, hotkey: String = HotkeyService.presets[0].label) -> TipCopy {
        switch (lang, topic) {
        case (.zhHans, .back):
            return TipCopy(
                short: "回桌快捷键",
                title: "一键显示或隐藏仪表盘",
                intro: "按 \(hotkey) 回到桌面，再按一次就能重新显示 bardesk。",
                first: "快捷键与其他应用冲突时，可在「设置 → 通用 → 快捷键」里换一组。",
                second: "仪表盘挡住菜单栏时，点一下仪表盘，再按 ⌘ , 打开设置。"
            )
        case (.en, .back):
            return TipCopy(
                short: "Keyboard Shortcut",
                title: "Show or hide the dashboard",
                intro: "Press \(hotkey) to return to your desktop. Press it again to bring bardesk back.",
                first: "If another app uses this shortcut, choose a new one in Settings → General → Hotkey.",
                second: "Can’t reach the menu bar? Click the dashboard and press ⌘, to open Settings."
            )
        case (.zhHans, .all):
            return TipCopy(
                short: t(.menuAllScreens),
                title: "在所有屏幕上同步显示",
                intro: "在菜单栏的「屏幕 → 所有屏幕」中选择回桌方式，回桌键就能同时控制所有仪表盘。",
                first: "右键点按任一仪表盘，选择「隐藏 bardesk」即可全部隐藏。",
                second: "想只用一块屏幕时，在「屏幕」菜单中点选它的名称。"
            )
        case (.en, .all):
            return TipCopy(
                short: t(.menuAllScreens),
                title: "Show bardesk on every display",
                intro: "Choose a return option under Screens → All Displays. One shortcut now controls every dashboard.",
                first: "Right-click any dashboard and choose Hide bardesk to hide them all.",
                second: "To go back to one display, choose its name in the Screens menu."
            )
        case (.zhHans, .verify):
            return TipCopy(
                short: "回桌验证",
                title: "回桌前验证身份",
                intro: "在「屏幕 → 所有屏幕」中选择「验证后回桌」。用回桌键隐藏仪表盘时，macOS 会请你验证身份。",
                first: "这项功能仅在「所有屏幕」模式下生效，需要 macOS 15 或更高版本和登录密码。",
                second: "回桌验证不能代替系统锁屏。离开电脑时，请锁定 Mac。"
            )
        case (.en, .verify):
            return TipCopy(
                short: t(.verifyReturn),
                title: "Verify before returning to the desktop",
                intro: "Choose Screens → All Displays → Verify on Return. macOS will ask you to verify your identity when you use the shortcut to hide bardesk.",
                first: "This option only applies to All Displays and requires macOS 15 or later and a login password.",
                second: "This does not lock your Mac. Use Lock Screen when you step away."
            )
        case (.zhHans, .layout):
            return TipCopy(
                short: "分屏布局",
                title: "为每块屏幕单独排版",
                intro: "打开「设置 → 组件布局」，在「目标屏幕」中选择要调整的屏幕。",
                first: "用上下箭头调整组件顺序。有多列时，还可以把支持的组件设为 2 格宽。",
                second: "每块屏幕分别记住自己的布局。切换编辑对象时，其他屏幕保留原来的排版。"
            )
        case (.en, .layout):
            return TipCopy(
                short: "Display Layouts",
                title: "Give each display its own layout",
                intro: "Open Settings → Widget Layout and choose the display you want to edit under Target screen.",
                first: "Use the arrows to reorder widgets. With multiple columns, you can make supported widgets two cells wide.",
                second: "Each display remembers its layout. Editing one leaves the others unchanged."
            )
        case (.zhHans, .quota):
            return TipCopy(
                short: "AI 额度翻页",
                title: "左右点按，切换 AI 额度页",
                intro: "有多页额度时，点组件左半边看上一页，点右半边看下一页。",
                first: "双格组件也从正中间分为左右两半。只有一页时，点按不会翻页。",
                second: "翻页不会重新查询。要查看最新额度，请在菜单栏选择「AI 额度 → 立即刷新」。"
            )
        case (.en, .quota):
            return TipCopy(
                short: "AI Quota Pages",
                title: "Page through your AI quotas",
                intro: "Click the left half of the widget to go back one page or the right half to go forward.",
                first: "The same split applies to two-cell widgets. If there’s only one page, clicking has no effect.",
                second: "Changing pages uses cached data. For the latest figures, choose AI Quotas → Refresh Now from the menu bar."
            )
        case (.zhHans, .wall):
            return TipCopy(
                short: "壁纸预览",
                title: "先预览，再换壁纸",
                intro: "打开「设置 → 背景与屏幕」，点缩略图预览壁纸。预览时，仪表盘仍显示原来的背景。",
                first: "选好后点「设为壁纸」。如果正在自动切换，固定一张壁纸会暂停轮播。",
                second: "想直接换图，也可以在菜单栏的「背景」中选择动态或静态壁纸。"
            )
        case (.en, .wall):
            return TipCopy(
                short: "Wallpaper Preview",
                title: "Preview a wallpaper before applying it",
                intro: "In Settings → Background & Screen, click a thumbnail to preview it. Your dashboard keeps its current background.",
                first: "Click Set wallpaper to apply your choice. Pinning a wallpaper pauses rotation.",
                second: "To switch without a preview, choose a wallpaper from Background in the menu bar."
            )
        case (.zhHans, .agent):
            return TipCopy(
                short: "与智能体协作",
                title: "让智能体保持 bardesk 置顶",
                intro: "把这段提示发给智能体，请它直接操作被遮住的窗口。",
                first: "",
                second: ""
            )
        case (.en, .agent):
            return TipCopy(
                short: "AI Agents",
                title: "Ask your agent to keep bardesk on top",
                intro: "Paste this prompt into your chat to ask the agent to work directly with the window behind bardesk.",
                first: "",
                second: ""
            )
        }
    }
}
