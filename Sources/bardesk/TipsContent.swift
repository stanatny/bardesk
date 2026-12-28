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
                short: t(.tabAway),
                title: "离席时遮挡所有屏幕",
                intro: "在菜单栏选择「立即离席」。按离席快捷键，或右键点按任一屏幕选择回桌，即可恢复原来的显示状态。",
                first: "打开「设置 → 离席模式」，点「识别屏幕」查看编号，再给每块屏选择仅背景、时钟或自选组件。",
                second: "离席布局和背景单独保存。AI 额度沿用日常的账号和查询设置。"
            )
        case (.en, .all):
            return TipCopy(
                short: t(.tabAway),
                title: "Cover every display while you’re away",
                intro: "Choose Start Away Mode from the menu bar. To restore your previous view, press the Away shortcut or right-click any display and choose the return option.",
                first: "In Settings → Away Mode, click Identify. Select each display and choose a wallpaper alone, a clock or widgets.",
                second: "Away layouts and wallpapers are separate. AI Quotas uses the same accounts and refresh settings as your dashboard."
            )
        case (.zhHans, .verify):
            return TipCopy(
                short: "回桌验证",
                title: "选择离席后的回桌方式",
                intro: "默认直接回桌。需要 macOS 验证身份时，在「设置 → 离席模式」选择「验证后回桌」。",
                first: "验证需要 macOS 15 或更高版本，且当前账户已设置登录密码。取消验证会保留离席画面。",
                second: "回桌验证只用于离席模式。需要锁定 Mac 时，请使用系统锁屏。"
            )
        case (.en, .verify):
            return TipCopy(
                short: t(.verifyReturn),
                title: "Choose how to leave Away Mode",
                intro: "Return Directly is the default. To have macOS verify your identity, choose Settings → Away Mode → Verify on Return.",
                first: "Verification requires macOS 15 or later and a login password. Cancelling leaves Away Mode on.",
                second: "Verification only applies to Away Mode. Use Lock Screen to lock your Mac."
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
