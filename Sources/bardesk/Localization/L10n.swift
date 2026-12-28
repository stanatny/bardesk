import Foundation
import SwiftUI

// MARK: - 多语言：纯 Swift 字典层（CLT 直接构建，无需 .strings / .xcstrings）

/// 界面语言偏好（持久化值）：跟随系统 / 简体中文 / English
enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system
    case zhHans
    case en

    var id: String { rawValue }

    /// 语言名称：自身名称用该语言书写，「跟随系统」随当前界面语言
    func title(_ t: L10nTable) -> String {
        switch self {
        case .system: return t.t(.langSystem)
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    /// 把偏好解析成实际生效的语言
    func resolve() -> ResolvedLanguage {
        switch self {
        case .zhHans: return .zhHans
        case .en: return .en
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("zh") ? .zhHans : .en
        }
    }
}

/// 实际生效的语言
enum ResolvedLanguage: Equatable {
    case zhHans
    case en
}

/// 多语言字典键。中英两份字典都是对 key 的穷举 switch，漏译会直接编译失败。
enum L10nKey: String, CaseIterable {
    // 菜单栏与窗口
    case menuHide, menuShow, menuHotkeyConflict
    case menuSkin, menuBackground, menuScreens, menuLayout, menuReselectScreen, menuKeepOnTop
    case menuAllScreens, menuAllScreensHelp
    case returnDirectly, verifyReturn, verifyReturnHelp, verifyReturnNeedsPassword, verifyReturnUnavailable
    case verifyReturnReason, verifyDisableReason, verifyQuitReason, verifyReturnFailed
    case menuSwitchSkin, menuQuickBackground
    case menuNextBackground, menuUpdateAvailable, menuCheckUpdates, menuCheckUpdatesFormat
    case menuUnlockWindow, menuLockWindow, menuAbout, menuAutoSwitch
    case aboutDescription, aboutVersion, aboutBuild, aboutProject, aboutDeveloper
    case backgroundType, backgroundDynamic, backgroundStill, dynamicAurora, dynamicCosmos, dynamicCorona, dynamicOcean
    case dynamicMist, dynamicKoi, dynamicDrive, dynamicPrism, dynamicDune, dynamicBeacon
    case backgroundPausedHidden, backgroundDynamicPlaying, backgroundFrozenLowPower, backgroundFrozenReduceMotion, backgroundFrozenUnavailable, backgroundTypeSlideshowHint
    case menuPreferences, menuQuit, menuCheckAuto, menuCheckManual
    case prefsWindowTitle, pickerWindowTitle, pickerTitle, pickerBody, pickerMain, pickerRecommended, pickerPoints, pickerRetina, pickerChoose
    case pickerChooseAll, pickerAllShortcut, pickerAllMenu
    case skinDial, skinMatrix
    case themeSolid, themeAuroraSoft, themeAurora, themeSynthwave, themeChrome, themeNebula, themeAbyss, themeDatastream
    case themeSolarCorona, themeCyberNight, themeArcticGlacier, themeAmethystDust, themeJadeMist, themeCustomImage
    case themePineInlet, themeRedCanyon, themeQuietLanes, themeBlueHour, themeTeaTerraces, themeSilkDusk, themeTidalSand, themeCopperInk
    case layoutAuto, layoutCompact, layoutRegular
    case presetLite4, presetClassic5, presetDev6, presetWide4x2, presetCustom, customLayoutHint
    case densityFull, densityCompact, densityMinimal, gridChipFormat, layoutColumnsFormat, statusChipFormat
    // 组件标题与说明
    case quotaTitle, quotaSummary, quotaPrevious, quotaNext, quotaRefresh
    case clockTitle, cpuTitle, memoryTitle, networkTitle, diskTitle, gpuTitle, batteryTitle, thermalPowerTitle, powerTitle, thermalTitle
    case gpuShortTitle, thermalPowerShortTitle
    case clockSummary, cpuSummary, memorySummary, networkSummary, diskSummary, gpuSummary, batterySummary, thermalPowerSummary, powerSummary, thermalSummary
    // 组件副文案（含格式化占位）
    case cpuCaption, cpuCaptionMatrix, memoryCaption, memoryCaptionMatrix
    case diskCaption, diskCaptionMatrix, networkCaptionUnavailable
    case gpuCaption, gpuCaptionMatrix
    case batteryCharging, batteryOnAC, batteryFull, batteryOnBattery, batteryNotCharging
    case batteryTimeToFull, batteryTimeLeft, batteryCaptionNoBattery, batteryHealth
    case gpuCaptionCompact, thermalCaptionMatrix
    case thermalPressureNominal, thermalPressureFair, thermalPressureSerious, thermalPressureCritical
    case fanCaption, fanless, powerCaption, powerCaptionNoPeak, powerHistoryLabel, powerHistoryShort, powerHistoryPeak, powerHistoryNoPeak, powerHistoryHelp, thermalCaption, thermalSourceFallback
    case thermalShortNominal, thermalShortFair, thermalShortSerious, thermalShortCritical
    case matrixSocTemp, matrixSystemPower, matrixFanSpeed, noFan
    // 皮肤内固定文字
    case todayProgress, weekProgress, localTime, axisCores, chartPast, chartNow, unavailable
    // 偏好设置
    case tabWidgets, tabCanvas, tabGeneral, tabAway
    // 背景引擎
    case motionSection, motionStill, motionSubtle, motionShader, motionVideo
    case motionLevelStill, motionLevelSubtle, motionLevelShader
    case motionSpeed, motionSpeedSlow, motionSpeedNormal, motionSpeedFast, dimmingLabel, dimmingLighter, dimmingDarker
    case prefsPerDisplayNote, prefsCanvasSection, gridLayoutLabel, canvasAnchorHint, motionThemeSection, motionStatusFormat
    case customMediaCard, customVideoTitle, clearCustomImage, guardSection, guardBody
    case videoChoose, videoClear, videoNone, videoHint, videoUnplayable, videoLoopNote
    case galleryAll, galleryNew, galleryLandscape, gallerySky
    case galleryArt, gallerySearch, galleryNoResults, galleryReset
    case galleryPrevious, galleryNext, galleryCurrent, galleryReveal
    case galleryRotation, galleryCount, gallerySelectAll, galleryClear
    case galleryCancel, galleryReplace, galleryClearSearch, galleryRotationAll
    case galleryRotationCount
    case previewApply, previewInUse, previewPin, previewPrevious
    case previewNext, previewPause, previewPlay, previewStartRotation
    case previewLabel, previewUnavailable, previewImageFailed, previewAdd, previewRemove
    case slideshowOrder, slideshowSequential, slideshowShuffle, slideshowCustom, slideshowCustomSeconds
    case slideshowTransitionDuration, slideshowTransitionHint, slideshowTransitionSecondsFormat
    case slideshowSection, slideshowOff, slideshow15m, slideshow30m, slideshow1h, slideshowOnWake, slideshowThemes, slideshowAllHint
    case demotedLowPower, demotedReduceMotion, demotedNoShader
    // 软件更新
    case updateSection, autoCheckUpdates, checkNow, checkingUpdate, upToDate, updateCheckFailed, lastCheckedNever, lastCheckedAt, lastCheckedFailed
    case includeAlphaUpdates, includeAlphaHint, updateInstallAlphaPrompt, updateKeepAlphaPrompt
    case updateWindowTitle, updateVersionFormat, releaseNotes, updateSizeFormat, updateDownloadAndInstall, updateLater
    case updateStageDownloading, updateStageVerifying, updateStageInstalling, updateReadOnlyHint, updateFailed, updateCurrentVersion
    case updateFoundFormat, updateFoundStableFormat, updateOpenButton
    case updateClose, updateRetry, updateErrorTitle, updateLatestTitle, updateLatestAlpha, updateLatestStable
    case updateChannelAlpha, updateChannelStable, updateChannelUnknown, updateInstallPrompt, updateInstallStablePrompt, updateNotesEmpty
    case updateFailAccessDenied, updateFailRateLimited, updateFailRateLimitedRetry
    case updateFailChecksum, updateFailArchive, updateFailBundle, updateFailVersion, updateFailSignature, updateFailNoAsset, updateFailNetwork, updateFailGeneric
    case targetScreen, screenUnavailable, layoutPresets, gridColumns, gridRows, autoValue, widgetWidth, widthOneCell, widthTwoCells
    case allDisplaysCanvasHint, allDisplaysEditingHint
    case widgetOrderHint, batteryAutoHidden, showBatteryAnyway, resetScreen
    case canvasSize, canvasFullScreen, canvasCustom, canvasWidth, canvasHeight, canvasAnchor, canvasOffsetX, canvasOffsetY, canvasCornerRadius
    case unlockWindow, lockWindow, unlockHint, pxUnit
    case keepOnTop, launchAtLogin, launchAtLoginHint, refreshInterval, secondsFormat
    case launchAtLoginApprovalRequired, launchAtLoginOpenSettings, launchAtLoginFailed
    case networkTile, networkAuto, networkStatusOnly, netLiveSuffix, netUploadFormat
    case languageLabel, langSystem
    case hotkeySection, hotkeyBossKey, hotkeyTaken, hotkeyHint
    case menuTips, tipsTitle, agentTipPaste, agentTipPrompt, agentTipHint, agentTipCopy, agentTipCopied, agentTipCopyFailed
    case unlockBarHint, layoutLabel, scaleLabel, autoScale, reorderStart, reorderDone, gridOverflow, displayFallback, layoutCustom
}

/// 多语言查表器：作为 SwiftUI 环境值下发，语言切换时整棵界面树随之刷新
struct L10nTable: Equatable {
    let lang: ResolvedLanguage

    /// 在系统区域设置和应用语言不一致时，日期仍按界面语言显示。
    var locale: Locale { Locale(identifier: lang == .zhHans ? "zh_CN" : "en_US") }

    func lastCheckDate(_ date: Date?) -> String {
        date?.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)) ?? t(.lastCheckedNever)
    }

    /// 供 AppKit（菜单栏、窗口标题）使用的当前表
    static var current = L10nTable(lang: .zhHans)

    func t(_ key: L10nKey) -> String {
        lang == .zhHans ? Self.zh(key) : Self.en(key)
    }

    /// 带格式化参数的文案
    func f(_ key: L10nKey, _ args: CVarArg...) -> String {
        String(format: t(key), arguments: args)
    }

    // MARK: 简体中文

    private static func zh(_ key: L10nKey) -> String {
        switch key {
        case .menuHide: return "隐藏 bardesk"
        case .menuShow: return "显示 bardesk"
        case .menuHotkeyConflict: return "⚠ 快捷键 %@ 冲突…"
        case .menuSkin: return "皮肤"
        case .menuSwitchSkin: return "皮肤"
        case .menuBackground: return "背景"
        case .menuQuickBackground: return "快速切换主题背景"
        case .menuScreens: return "屏幕"
        case .menuLayout: return "布局"
        case .menuReselectScreen: return "重新选屏…"
        case .menuAllScreens: return "所有屏幕"
        case .menuAllScreensHelp: return "保持亮屏，仍可锁屏。右键点按任一仪表盘可全部隐藏。"
        case .returnDirectly: return "直接回桌"
        case .verifyReturn: return "验证后回桌"
        case .verifyReturnHelp: return "返回桌面前由 macOS 验证身份。此功能不能代替系统锁屏。"
        case .verifyReturnNeedsPassword: return "请先为当前 Mac 账户设置登录密码。"
        case .verifyReturnUnavailable: return "需要 macOS 15 或更高版本，且系统能确认已设置登录密码。"
        case .verifyReturnReason: return "验证身份以返回桌面。"
        case .verifyDisableReason: return "验证身份以切换到直接回桌。"
        case .verifyQuitReason: return "验证身份以退出 bardesk。"
        case .verifyReturnFailed: return "macOS 未能验证身份。请重试。"
        case .menuKeepOnTop: return "保持置顶"
        case .menuNextBackground: return "切换下一张背景"
        case .menuUpdateAvailable: return "发现新版本 %@"
        case .menuCheckUpdates: return "检查更新"
        case .menuCheckUpdatesFormat: return "检查更新…（当前 %@）"
        case .menuCheckAuto: return "自动"
        case .menuCheckManual: return "手动"
        case .menuUnlockWindow: return "解锁窗口"
        case .menuLockWindow: return "锁定窗口"
        case .menuAbout: return "关于 bardesk"
        case .aboutDescription: return "常驻屏幕的系统仪表盘"
        case .aboutVersion: return "版本 %@"
        case .aboutBuild: return "构建 %@"
        case .aboutProject: return "项目主页"
        case .aboutDeveloper: return "由 %@ 独立开发"
        case .backgroundType: return "壁纸类型"
        case .backgroundDynamic: return "动态壁纸"
        case .backgroundStill: return "静态壁纸"
        case .dynamicAurora: return "流动极光"
        case .dynamicCorona: return "日冕风暴"
        case .dynamicOcean: return "深海流光"
        case .dynamicMist: return "云岫"
        case .dynamicKoi: return "锦池"
        case .dynamicDrive: return "霓虹雨窗"
        case .dynamicPrism: return "流光琉璃"
        case .dynamicDune: return "月泉古城"
        case .dynamicBeacon: return "月下灯塔"
        case .dynamicCosmos: return "宇宙星云"
        case .backgroundPausedHidden: return "仪表盘隐藏：暂停动画"
        case .backgroundDynamicPlaying: return "正在播放"
        case .backgroundFrozenLowPower: return "低电量：暂停动画"
        case .backgroundFrozenReduceMotion: return "减弱动态效果：暂停动画"
        case .backgroundFrozenUnavailable: return "动态渲染不可用：显示预览"
        case .backgroundTypeSlideshowHint: return "自动切换只使用当前类型的壁纸；动态和静态分别保存设置。"

        case .menuPreferences: return "设置…"
        case .menuQuit: return "退出 bardesk"
        case .prefsWindowTitle: return "设置"
        case .pickerWindowTitle: return "bardesk · 选择屏幕"
        case .pickerTitle: return "要在哪些屏幕上显示 bardesk？"
        case .pickerBody: return "只选一块屏幕时，断开后会隐藏 bardesk。重新连接后请手动显示。"
        case .pickerChooseAll: return "全选"
        case .pickerAllShortcut: return "按 %@ 在所有屏幕上同时显示或隐藏"
        case .pickerAllMenu: return "从菜单栏在所有屏幕上同时显示或隐藏"
        case .pickerMain: return "主屏"
        case .pickerRecommended: return "推荐 · 长条屏"
        case .pickerPoints: return "%d × %d 点"
        case .pickerRetina: return " · Retina"
        case .pickerChoose: return "选择此屏"
        case .skinDial: return "A · 刻度台"
        case .skinMatrix: return "B · 点阵刻度"
        case .themeSolid: return "素色"
        case .themeAuroraSoft: return "弱极光"
        case .themeAurora: return "极光"
        case .themeSynthwave: return "赛博网格"
        case .themeChrome: return "液态金属"
        case .themeNebula: return "星云"
        case .themeAbyss: return "深海荧光"
        case .themeDatastream: return "数据流"
        case .themeSolarCorona: return "熔岩日冕"
        case .themeCyberNight: return "赛博霓虹夜"
        case .themeArcticGlacier: return "极地冰川"
        case .themeAmethystDust: return "紫晶星尘"
        case .themeJadeMist: return "翡翠光雾"
        case .themePineInlet: return "松湾"
        case .themeRedCanyon: return "赤峡"
        case .themeQuietLanes: return "水巷"
        case .themeBlueHour: return "蓝调山脊"
        case .themeTeaTerraces: return "茶山"
        case .themeSilkDusk: return "暮绸"
        case .themeTidalSand: return "潮痕"
        case .themeCopperInk: return "墨金"
        case .themeCustomImage: return "自定义图片"
        case .layoutAuto: return "自动"
        case .layoutCompact: return "紧凑（长条屏）"
        case .layoutRegular: return "常规（标准屏）"
        case .presetLite4: return "精简 4 格"
        case .presetClassic5: return "经典 5 格"
        case .presetDev6: return "开发者 6 格"
        case .presetWide4x2: return "宽屏 4×2 全量"
        case .presetCustom: return "自定义"
        case .customLayoutHint: return "开启或关闭任意组件，拖动或使用箭头调整顺序。关闭的组件会保留在列表中，随时可以加回。"
        case .densityFull: return "全量点亮"
        case .densityCompact: return "紧凑"
        case .densityMinimal: return "极简"
        case .gridChipFormat: return "%d×%d · %@"
        case .layoutColumnsFormat: return "自定义 %d 列"
        case .statusChipFormat: return "%@ · %@（%@）"
        case .clockTitle: return "时间"
        case .cpuTitle: return "处理器"
        case .memoryTitle: return "内存"
        case .networkTitle: return "网络"
        case .diskTitle: return "存储"
        case .gpuTitle: return "图形处理器"
        case .batteryTitle: return "电池"
        case .thermalPowerTitle: return "温控与功耗"
        case .quotaTitle: return "AI 额度"
        case .quotaSummary: return "周期剩余、重置时间和 API 余额"
        case .quotaPrevious: return "上一页"
        case .quotaNext: return "下一页"
        case .quotaRefresh: return "立即刷新"
        case .powerTitle: return "功耗走势"
        case .thermalTitle: return "温度与风扇"
        case .gpuShortTitle: return "图形"
        case .thermalPowerShortTitle: return "温控功耗"
        case .clockSummary: return "12H 三针表盘 + 外圈 24H 日进度"
        case .cpuSummary: return "各核心实时负载"
        case .memorySummary: return "统一内存占用"
        case .networkSummary: return "连接状态与实时速率"
        case .diskSummary: return "启动卷占用"
        case .gpuSummary: return "渲染负载 + 瓦片管线 + 显存"
        case .batterySummary: return "电量、充放电功率与健康度"
        case .thermalPowerSummary: return "温度分区、风扇、实时功耗与 30 秒走势"
        case .powerSummary: return "整机功耗与 30 秒走势"
        case .thermalSummary: return "SoC 温度分区与风扇转速"
        case .cpuCaption: return "平均负载 · %d 核心"
        case .cpuCaptionMatrix: return "%d 核平均负载"
        case .memoryCaption: return "统一内存 · 已用 %d%%"
        case .memoryCaptionMatrix: return "已用容量 · %d%%"
        case .diskCaption: return "%@ · %@"
        case .diskCaptionMatrix: return "%@ · %@"
        case .networkCaptionUnavailable: return "接口入站计数不可用"
        case .gpuCaption: return "渲染 %d%% · 瓦片 %d%% · 显存 %@"
        case .gpuCaptionMatrix: return "渲染 %d%% · 瓦片 %d%% · %@"
        case .batteryCharging: return "充电中"
        case .batteryOnAC: return "已接电源"
        case .batteryFull: return "已充满"
        case .batteryOnBattery: return "电池供电"
        case .batteryNotCharging: return "未充电"
        case .batteryTimeToFull: return "约 %d 分钟充满"
        case .batteryTimeLeft: return "剩余 %d 分钟"
        case .batteryCaptionNoBattery: return "外接电源 · 无内置电池"
        case .gpuCaptionCompact: return "显存 %@ · 瓦片 %d%%"
        case .thermalCaptionMatrix: return "%d 路分区监控 · %@"
        case .batteryHealth: return "健康度 %d%%"
        case .thermalPressureNominal: return "热压力正常"
        case .thermalPressureFair: return "热压力偏高"
        case .thermalPressureSerious: return "热压力较高"
        case .thermalPressureCritical: return "热压力严重"
        case .fanCaption: return "风扇 %d RPM"
        case .fanless: return "无风扇 · 被动散热"
        case .powerCaption: return "PSTR 整机 · 30秒峰值 %.1f W"
        case .powerCaptionNoPeak: return "PSTR 整机"
        case .powerHistoryLabel: return "功耗走势 30 秒"
        case .powerHistoryShort: return "功耗 30s"
        case .powerHistoryPeak: return "峰值 %.1f W"
        case .powerHistoryNoPeak: return "峰值 —"
        case .powerHistoryHelp: return "最近 30 秒的整机功耗（W），越高越耗电，最右侧为当前读数。"
        case .thermalCaption: return "SoC 峰值 %d°C · %@"
        case .thermalSourceFallback: return "系统热压力"
        case .thermalShortNominal: return "正常"
        case .thermalShortFair: return "偏高"
        case .thermalShortSerious: return "较高"
        case .thermalShortCritical: return "严重"
        case .matrixSocTemp: return "SoC 芯片温度"
        case .matrixSystemPower: return "整机实时功耗"
        case .matrixFanSpeed: return "散热风扇转速"
        case .noFan: return "无风扇"
        case .todayProgress: return "当日进度"
        case .weekProgress: return "本周进度"
        case .localTime: return "本地时间"
        case .axisCores: return "核心"
        case .chartPast: return "−30 秒"
        case .chartNow: return "现在"
        case .unavailable: return "—"
        case .tabWidgets: return "组件布局"
        case .tabCanvas: return "背景与屏幕"
        case .tabAway: return "离席模式"
        case .tabGeneral: return "通用"
        case .targetScreen: return "目标屏幕"
        case .screenUnavailable: return "目标屏幕未连接"
        case .allDisplaysCanvasHint: return "全选时铺满所有屏幕。选回单块屏幕后恢复原画布。"
        case .allDisplaysEditingHint: return "正在编辑所选屏幕，其他屏幕保留各自的布局。"
        case .layoutPresets: return "布局预设"
        case .gridColumns: return "网格列数"
        case .gridRows: return "网格行数"
        case .autoValue: return "自动"
        case .widgetWidth: return "占用列宽"
        case .widthOneCell: return "1 格"
        case .widthTwoCells: return "2 格"
        case .widgetOrderHint: return "拖拽或用箭头调整顺序；关闭的组件不会采样。"
        case .batteryAutoHidden: return "未检测到内置电池，已自动隐藏。"
        case .showBatteryAnyway: return "仍然显示"
        case .resetScreen: return "恢复此屏默认配置"
        case .canvasSize: return "画布尺寸"
        case .canvasFullScreen: return "整屏铺满"
        case .canvasCustom: return "自定义尺寸与停靠"
        case .canvasWidth: return "宽度"
        case .canvasHeight: return "高度"
        case .canvasAnchor: return "停靠锚点"
        case .canvasOffsetX: return "水平偏移"
        case .canvasOffsetY: return "垂直偏移"
        case .canvasCornerRadius: return "圆角 / 窗边"
        case .unlockWindow: return "解锁窗口以拖动 / 缩放"
        case .lockWindow: return "重新锁定"
        case .unlockHint: return "解锁后按住顶部操作条拖动窗口，拉右下角手柄缩放；完成后再锁定。位置与尺寸按屏幕记住。"
        case .pxUnit: return "px"
        case .keepOnTop: return "保持置顶（盖住菜单栏与其他应用）"
        case .launchAtLogin: return "开机启动"
        case .launchAtLoginHint: return "需安装到 /Applications 后方可启用开机启动"
        case .launchAtLoginApprovalRequired: return "请在「系统设置 → 通用 → 登录项」中允许 bardesk。"
        case .launchAtLoginOpenSettings: return "打开登录项设置"
        case .launchAtLoginFailed: return "无法修改开机启动。请确认应用已放入「应用程序」，并检查系统登录项设置。"
        case .refreshInterval: return "刷新间隔"
        case .secondsFormat: return "%d 秒"
        case .networkTile: return "网络格显示"
        case .networkAuto: return "实时流量（异常自动降级）"
        case .networkStatusOnly: return "仅显示连接状态"
        case .netLiveSuffix: return "实时双通道"
        case .netUploadFormat: return "%@ · ↑ %@ %@"
        case .languageLabel: return "界面语言"
        case .langSystem: return "跟随系统"
        case .hotkeySection: return "快捷键"
        case .hotkeyBossKey: return "回桌键（显示 / 隐藏）"
        case .hotkeyTaken: return "快捷键被其他应用占用，请换一个"
        case .hotkeyHint: return "窗口内按 ⌘ , 打开本面板；菜单栏图标可随时访问。"
        case .menuTips: return "使用技巧…"
        case .tipsTitle: return "使用技巧"
        case .agentTipPaste: return "现在可以粘贴到指定对话中。"
        case .agentTipPrompt: return "未经我明确同意，不得退出或隐藏 bardesk、取消置顶或更改选屏。遇到遮挡，优先直接操作目标窗口。仍无法继续就停下说明原因。"
        case .agentTipHint: return "只复制文字，不会自动发送。"
        case .agentTipCopy: return "复制提示"
        case .agentTipCopied: return "已复制"
        case .agentTipCopyFailed: return "复制失败，请选中上方文字手动复制。"
        case .unlockBarHint: return "按住拖动窗口"
        case .displayFallback: return "显示器"
        case .layoutLabel: return "布局"
        case .layoutCustom: return "自定义"
        case .scaleLabel: return "缩放"
        case .autoScale: return "自动 (100%)"
        case .reorderStart: return "调整顺序"
        case .reorderDone: return "完成"
        case .gridOverflow: return "超出网格，未显示：%@"
        case .motionSection: return "动效"
        case .motionStill: return "静态"
        case .motionSubtle: return "轻量动态"
        case .motionShader: return "着色器"
        case .motionVideo: return "视频"
        case .motionLevelStill: return "静态"
        case .motionLevelSubtle: return "CA 60fps"
        case .motionLevelShader: return "Metal 24fps"
        case .motionSpeed: return "动态流速与渲染档"
        case .motionSpeedSlow: return "慢"
        case .motionSpeedNormal: return "标准"
        case .motionSpeedFast: return "快"
        case .dimmingLabel: return "背景暗化遮罩"
        case .dimmingLighter: return "亮"
        case .dimmingDarker: return "暗"
        case .videoChoose: return "选择视频…"
        case .videoClear: return "清除视频"
        case .videoNone: return "尚未选择视频，当前显示主题图。"
        case .videoHint: return "静音循环播放，建议用较短的视频。"
        case .videoUnplayable: return "视频无法播放（%@），已回到主题图。请重新选择。"
        case .videoLoopNote: return "视频循环"
        case .prefsPerDisplayNote: return "按显示器独立记忆"
        case .prefsCanvasSection: return "画布尺寸与停靠锚点"
        case .gridLayoutLabel: return "网格排布（列 × 行）"
        case .canvasAnchorHint: return "在屏幕内按锚点与偏移停靠"
        case .motionThemeSection: return "动态主题背景"
        case .motionStatusFormat: return "%@已开启"
        case .customMediaCard: return "+ 自定义图 / 视频"
        case .customVideoTitle: return "自定义视频"
        case .clearCustomImage: return "清除自定义图片"
        case .guardSection: return "动态节能护栏"
        case .guardBody: return "老板键隐藏 / 锁屏自动静帧；低电量自动切静态"
        case .slideshowSection: return "自动切换背景"
        case .menuAutoSwitch: return "自动切换"
        case .galleryAll: return "全部"
        case .galleryNew: return "新增"
        case .galleryLandscape: return "风景"
        case .gallerySky: return "星空"
        case .galleryArt: return "光影"
        case .gallerySearch: return "搜索壁纸"
        case .galleryNoResults: return "没有匹配的壁纸"
        case .galleryReset: return "清除筛选"
        case .galleryPrevious: return "上一页"
        case .galleryNext: return "下一页"
        case .galleryCurrent: return "当前 · %@"
        case .galleryReveal: return "定位当前壁纸"
        case .galleryRotation: return "轮播选图"
        case .galleryCount: return "已选 %d / %d"
        case .gallerySelectAll: return "全选"
        case .galleryClear: return "清空"
        case .galleryCancel: return "取消"
        case .galleryReplace: return "更换…"
        case .galleryClearSearch: return "清除搜索"
        case .galleryRotationAll: return "全部 %d 张"
        case .galleryRotationCount: return "%d 张"
        case .previewApply: return "设为壁纸"
        case .previewInUse: return "使用中"
        case .previewPin: return "固定此张"
        case .previewPrevious: return "上一款"
        case .previewNext: return "下一款"
        case .previewPause: return "暂停预览"
        case .previewPlay: return "播放预览"
        case .previewStartRotation: return "开启轮播"
        case .previewLabel: return "预览"
        case .previewUnavailable: return "静态预览"
        case .previewImageFailed: return "无法读取图片，请重新选择"
        case .previewAdd: return "加入轮播"
        case .previewRemove: return "移出轮播"
        case .slideshowOrder: return "切换顺序"
        case .slideshowSequential: return "顺序"
        case .slideshowShuffle: return "随机"
        case .slideshowCustom: return "自定义时间"
        case .slideshowCustomSeconds: return "每隔（秒）"
        case .slideshowTransitionDuration: return "过渡时长"
        case .slideshowTransitionHint: return "静态图片平滑淡入淡出；设为 0 秒立即切换。"
        case .slideshowTransitionSecondsFormat: return "%.1f 秒"
        case .slideshowOff: return "关闭"
        case .slideshow15m: return "每 15 分钟"
        case .slideshow30m: return "每 30 分钟"
        case .slideshow1h: return "每小时"
        case .slideshowOnWake: return "每次唤醒"
        case .slideshowThemes: return "参与轮播的主题"
        case .slideshowAllHint: return "未勾选时，轮换当前类型的全部内置壁纸。"
        case .demotedLowPower: return "低电量：已临时切到「%@」，接上电源后恢复。"
        case .demotedReduceMotion: return "系统开启了「减弱动态效果」：已临时切到「%@」。"
        case .demotedNoShader: return "本机无法编译着色器：已切到「%@」。"
        case .updateSection: return "软件更新"
        case .includeAlphaUpdates: return "接收 Alpha 版本"
        case .includeAlphaHint: return "Alpha 可能不稳定。未勾选时，即使当前是 Alpha，也只提示更新的正式版。"
        case .updateInstallAlphaPrompt: return "这是 Alpha 测试版。确认安装后，bardesk 将重新启动。"
        case .updateKeepAlphaPrompt: return "安装后将切换到正式版，仍会接收 Alpha 版本更新。"
        case .autoCheckUpdates: return "自动检查更新"
        case .checkNow: return "立即检查…"
        case .checkingUpdate: return "正在检查…"
        case .upToDate: return "已是最新版本（%@）"
        case .updateCheckFailed: return "检查失败：%@"
        case .lastCheckedNever: return "尚未检查"
        case .lastCheckedAt: return "上次检查：%@"
        case .lastCheckedFailed: return "上次检查：%@，没有成功（%@）"
        case .updateWindowTitle: return "更新 bardesk"
        case .updateVersionFormat: return "版本 %@"
        case .releaseNotes: return "更新内容"
        case .updateSizeFormat: return "%.1f MB"
        case .updateDownloadAndInstall: return "下载并安装"
        case .updateLater: return "稍后"
        case .updateStageDownloading: return "正在下载 %@"
        case .updateStageVerifying: return "正在校验…"
        case .updateStageInstalling: return "正在安装，应用即将重新启动…"
        case .updateReadOnlyHint: return "bardesk 所在位置不可写。请先把它拖入「应用程序」文件夹，再检查更新。"
        case .updateFailed: return "更新失败：%@"
        case .updateCurrentVersion: return "当前版本 %@"
        case .updateFoundFormat: return "发现新版本 %@"
        case .updateFoundStableFormat: return "发现正式版 %@"
        case .updateOpenButton: return "更新…"
        case .updateClose: return "关闭"
        case .updateRetry: return "重新检查"
        case .updateErrorTitle: return "未能完成更新"
        case .updateLatestTitle: return "已是最新版本"
        case .updateLatestAlpha: return "没有更高的正式版或 Alpha 版本。"
        case .updateLatestStable: return "没有更高的正式版。"
        case .updateChannelAlpha: return "检查范围：正式版和 Alpha 版"
        case .updateChannelStable: return "检查范围：仅正式版"
        case .updateChannelUnknown: return "更新通道不可用"
        case .updateInstallPrompt: return "安装后 bardesk 将重新启动。"
        case .updateInstallStablePrompt: return "安装后将切换到正式版，之后只接收正式版更新。"
        case .updateNotesEmpty: return "此版本未提供更新说明。"
        case .updateFailChecksum: return "校验和对不上，下载可能不完整。请稍后重试。"
        case .updateFailArchive: return "更新包无法解压。"
        case .updateFailBundle: return "更新包不是有效的 bardesk 应用。"
        case .updateFailVersion: return "更新包里的版本号与发布版本不一致。"
        case .updateFailSignature: return "更新包没有通过代码签名校验，已放弃安装。"
        case .updateFailNoAsset: return "这次发布没有附带可用的更新包（zip 与校验和）。"
        case .updateFailAccessDenied: return "GitHub 拒绝了更新请求。请稍后重试，或检查网络与代理设置。"
        case .updateFailRateLimited: return "GitHub 暂时限制了更新检查次数。请稍后重试。"
        case .updateFailRateLimitedRetry: return "GitHub 暂时限制了更新检查次数。请约 %@ 分钟后重试。"
        case .updateFailNetwork: return "网络错误：%@"
        case .updateFailGeneric: return "更新没有完成：%@"
        }
    }

    // MARK: English

    private static func en(_ key: L10nKey) -> String {
        switch key {
        case .menuHide: return "Hide bardesk"
        case .menuShow: return "Show bardesk"
        case .menuHotkeyConflict: return "⚠ Shortcut Conflict: %@…"
        case .menuSkin: return "Skin"
        case .menuSwitchSkin: return "Skin"
        case .menuBackground: return "Background"
        case .menuQuickBackground: return "Quick-switch Background"
        case .menuScreens: return "Screens"
        case .menuLayout: return "Layout"
        case .menuReselectScreen: return "Reselect Screen…"
        case .menuAllScreens: return "All Displays"
        case .menuAllScreensHelp: return "Keeps your Mac and displays awake without disabling lock. Right-click any dashboard to hide them all."
        case .returnDirectly: return "Return Directly"
        case .verifyReturn: return "Verify on Return"
        case .verifyReturnHelp: return "Verify with macOS before leaving Away Mode. This does not lock your Mac."
        case .verifyReturnNeedsPassword: return "Set a login password for this Mac account first."
        case .verifyReturnUnavailable: return "Requires macOS 15 or later and a detectable login password."
        case .verifyReturnReason: return "Verify your identity to return to the desktop."
        case .verifyDisableReason: return "Verify your identity to turn off Verify on Return."
        case .verifyQuitReason: return "Verify your identity to quit bardesk."
        case .verifyReturnFailed: return "macOS could not verify your identity. Please try again."
        case .menuKeepOnTop: return "Keep on Top"
        case .menuNextBackground: return "Next Background"
        case .menuUpdateAvailable: return "Update available %@"
        case .menuCheckUpdates: return "Check for update"
        case .menuCheckUpdatesFormat: return "Check for Updates… (now %@)"
        case .menuCheckAuto: return "Auto"
        case .menuCheckManual: return "Manual"
        case .menuUnlockWindow: return "Unlock Window"
        case .menuLockWindow: return "Lock Window"
        case .menuAbout: return "About bardesk"
        case .aboutDescription: return "Your always-on system dashboard"
        case .aboutVersion: return "Version %@"
        case .aboutBuild: return "Build %@"
        case .aboutProject: return "Project website"
        case .aboutDeveloper: return "Developed by %@"
        case .backgroundType: return "Wallpaper type"
        case .backgroundDynamic: return "Dynamic wallpapers"
        case .backgroundStill: return "Still wallpapers"
        case .dynamicAurora: return "Flowing Aurora"
        case .dynamicCorona: return "Solar Corona"
        case .dynamicOcean: return "Ocean Glow"
        case .dynamicMist: return "Mistbound"
        case .dynamicKoi: return "Koi Pond"
        case .dynamicDrive: return "Neon Rain"
        case .dynamicPrism: return "Prismatic Silk"
        case .dynamicDune: return "Moonwell Oasis"
        case .dynamicBeacon: return "Moonlit Beacon"
        case .dynamicCosmos: return "Cosmic Nebula"
        case .backgroundPausedHidden: return "Dashboard hidden: animation paused"
        case .backgroundDynamicPlaying: return "Playing"
        case .backgroundFrozenLowPower: return "Low power: animation paused"
        case .backgroundFrozenReduceMotion: return "Reduce Motion: animation paused"
        case .backgroundFrozenUnavailable: return "Motion unavailable: showing preview"
        case .backgroundTypeSlideshowHint: return "Auto-switch stays within this wallpaper type. Dynamic and still settings are saved separately."

        case .menuPreferences: return "Settings…"
        case .menuQuit: return "Quit bardesk"
        case .prefsWindowTitle: return "Settings"
        case .pickerWindowTitle: return "bardesk · Choose Displays"
        case .pickerTitle: return "Where should bardesk appear?"
        case .pickerBody: return "If you choose one display and it disconnects, bardesk hides. Choose Show after reconnecting."
        case .pickerChooseAll: return "Select All"
        case .pickerAllShortcut: return "%@ shows or hides bardesk on all displays"
        case .pickerAllMenu: return "Use the menu bar to show or hide bardesk on all displays"
        case .pickerMain: return "Main"
        case .pickerRecommended: return "Recommended"
        case .pickerPoints: return "%d × %d pt"
        case .pickerRetina: return " · Retina"
        case .pickerChoose: return "Use Screen"
        case .skinDial: return "A · Dial Desk"
        case .skinMatrix: return "B · Dot Matrix"
        case .themeSolid: return "Solid"
        case .themeAuroraSoft: return "Aurora Soft"
        case .themeAurora: return "Aurora"
        case .themeSynthwave: return "Synthwave"
        case .themeChrome: return "Chrome Flow"
        case .themeNebula: return "Nebula"
        case .themeAbyss: return "Abyss"
        case .themeDatastream: return "Datastream"
        case .themeSolarCorona: return "Solar Corona"
        case .themeCyberNight: return "Cyber Night"
        case .themeArcticGlacier: return "Arctic Glacier"
        case .themeAmethystDust: return "Amethyst Dust"
        case .themeJadeMist: return "Jade Mist"
        case .themePineInlet: return "Pine Inlet"
        case .themeRedCanyon: return "Red Canyon"
        case .themeQuietLanes: return "Canal Lights"
        case .themeBlueHour: return "Blue Hour"
        case .themeTeaTerraces: return "Tea Terraces"
        case .themeSilkDusk: return "Dusk Silk"
        case .themeTidalSand: return "Tidal Traces"
        case .themeCopperInk: return "Ink & Copper"
        case .themeCustomImage: return "Custom image"
        case .layoutAuto: return "Auto"
        case .layoutCompact: return "Compact (strip)"
        case .layoutRegular: return "Regular (standard)"
        case .presetLite4: return "Lite (4)"
        case .presetClassic5: return "Classic (5)"
        case .presetDev6: return "Developer (6)"
        case .presetWide4x2: return "Wide 4×2 Full"
        case .presetCustom: return "Custom"
        case .customLayoutHint: return "Toggle any widget, then drag or use the arrows to arrange it. Disabled widgets stay in the list so you can add them back."
        case .densityFull: return "Full detail"
        case .densityCompact: return "Compact"
        case .densityMinimal: return "Minimal"
        case .gridChipFormat: return "%d×%d · %@"
        case .layoutColumnsFormat: return "Custom · %d cols"
        case .statusChipFormat: return "%@ · %@ (%@)"
        case .clockTitle: return "Clock"
        case .cpuTitle: return "CPU"
        case .memoryTitle: return "Memory"
        case .networkTitle: return "Network"
        case .diskTitle: return "Storage"
        case .gpuTitle: return "GPU"
        case .batteryTitle: return "Battery"
        case .thermalPowerTitle: return "Thermals & Power"
        case .quotaTitle: return "AI Quotas"
        case .quotaSummary: return "Remaining limits, resets and API balance"
        case .quotaPrevious: return "Previous Page"
        case .quotaNext: return "Next Page"
        case .quotaRefresh: return "Refresh Now"
        case .powerTitle: return "Power History"
        case .thermalTitle: return "Temp & Fan"
        case .gpuShortTitle: return "GPU"
        case .thermalPowerShortTitle: return "Thermals"
        case .clockSummary: return "12-hour three-hand dial with a 24-hour day ring"
        case .cpuSummary: return "live load of every core"
        case .memorySummary: return "unified memory usage"
        case .networkSummary: return "connection status and live throughput"
        case .diskSummary: return "startup volume usage"
        case .gpuSummary: return "render + tiler utilization and VRAM"
        case .batterySummary: return "charge, power draw and battery health"
        case .thermalPowerSummary: return "temperature zones, fan, live power and a 30-second trend"
        case .powerSummary: return "system power with a 30-second trend"
        case .thermalSummary: return "SoC temperature zones and fan speed"
        case .cpuCaption: return "avg load · %d cores"
        case .cpuCaptionMatrix: return "%d-core average"
        case .memoryCaption: return "unified memory · %d%% used"
        case .memoryCaptionMatrix: return "%d%% in use"
        case .diskCaption: return "%@ · %@"
        case .diskCaptionMatrix: return "%@ · %@"
        case .networkCaptionUnavailable: return "inbound counter unavailable"
        case .gpuCaption: return "render %d%% · tiler %d%% · VRAM %@"
        case .gpuCaptionMatrix: return "render %d%% · tiler %d%% · %@"
        case .batteryCharging: return "Charging"
        case .batteryOnAC: return "Plugged in"
        case .batteryFull: return "Fully charged"
        case .batteryOnBattery: return "On battery"
        case .batteryNotCharging: return "Not charging"
        case .batteryTimeToFull: return "%d min to full"
        case .batteryTimeLeft: return "%d min left"
        case .batteryCaptionNoBattery: return "AC power · no built-in battery"
        case .gpuCaptionCompact: return "VRAM %@ · tiler %d%%"
        case .thermalCaptionMatrix: return "%d zones · %@"
        case .batteryHealth: return "Health %d%%"
        case .thermalPressureNominal: return "thermal pressure nominal"
        case .thermalPressureFair: return "thermal pressure elevated"
        case .thermalPressureSerious: return "thermal pressure high"
        case .thermalPressureCritical: return "thermal pressure critical"
        case .fanCaption: return "fan %d RPM"
        case .fanless: return "fanless · passive cooling"
        case .powerCaption: return "PSTR system · 30s peak %.1f W"
        case .powerCaptionNoPeak: return "PSTR system"
        case .powerHistoryLabel: return "POWER · 30s"
        case .powerHistoryShort: return "W · 30s"
        case .powerHistoryPeak: return "PEAK %.1f W"
        case .powerHistoryNoPeak: return "PEAK —"
        case .powerHistoryHelp: return "System power (W) over the last 30 seconds. Higher means more power. The latest reading is on the right."
        case .thermalCaption: return "SoC peak %d°C · %@"
        case .thermalSourceFallback: return "system thermal state"
        case .thermalShortNominal: return "NORMAL"
        case .thermalShortFair: return "ELEVATED"
        case .thermalShortSerious: return "HIGH"
        case .thermalShortCritical: return "CRITICAL"
        case .matrixSocTemp: return "SoC temperature"
        case .matrixSystemPower: return "system power"
        case .matrixFanSpeed: return "fan speed"
        case .noFan: return "NO FAN"
        case .todayProgress: return "Today"
        case .weekProgress: return "This week"
        case .localTime: return "Local time"
        case .axisCores: return "cores"
        case .chartPast: return "−30 s"
        case .chartNow: return "Now"
        case .unavailable: return "—"
        case .tabWidgets: return "Widget Layout"
        case .tabCanvas: return "Background & Screen"
        case .tabAway: return "Away Mode"
        case .tabGeneral: return "General"
        case .targetScreen: return "Target screen"
        case .screenUnavailable: return "Target screen unavailable"
        case .allDisplaysCanvasHint: return "In All Displays mode, bardesk fills each screen. Choose one display to restore its saved canvas."
        case .allDisplaysEditingHint: return "You’re editing the selected display. Other displays keep their own layouts."
        case .layoutPresets: return "Layout presets"
        case .gridColumns: return "Columns"
        case .gridRows: return "Rows"
        case .autoValue: return "Auto"
        case .widgetWidth: return "Width"
        case .widthOneCell: return "1 cell"
        case .widthTwoCells: return "2 cells"
        case .widgetOrderHint: return "Drag or use the arrows to reorder; disabled widgets are never sampled."
        case .batteryAutoHidden: return "No built-in battery detected, so it is hidden automatically."
        case .showBatteryAnyway: return "Show Anyway"
        case .resetScreen: return "Reset This Screen"
        case .canvasSize: return "Canvas size"
        case .canvasFullScreen: return "Full screen"
        case .canvasCustom: return "Custom size & docking"
        case .canvasWidth: return "Width"
        case .canvasHeight: return "Height"
        case .canvasAnchor: return "Anchor"
        case .canvasOffsetX: return "X offset"
        case .canvasOffsetY: return "Y offset"
        case .canvasCornerRadius: return "Corner radius"
        case .unlockWindow: return "Unlock to drag / resize"
        case .lockWindow: return "Lock Again"
        case .unlockHint: return "While unlocked, drag the top bar to move the window and pull the bottom-right handle to resize; lock it again when done. Position and size are remembered per screen."
        case .pxUnit: return "px"
        case .keepOnTop: return "Keep on top (cover the menu bar and other apps)"
        case .launchAtLogin: return "Launch at login"
        case .launchAtLoginHint: return "Install to /Applications to enable launch at login"
        case .launchAtLoginApprovalRequired: return "Allow bardesk in System Settings → General → Login Items."
        case .launchAtLoginOpenSettings: return "Open Login Items"
        case .launchAtLoginFailed: return "Could not change launch at login. Move bardesk to Applications and check Login Items in System Settings."
        case .refreshInterval: return "Refresh interval"
        case .secondsFormat: return "%d s"
        case .networkTile: return "Network tile"
        case .networkAuto: return "Live throughput (falls back on errors)"
        case .networkStatusOnly: return "Connection status only"
        case .netLiveSuffix: return "live up & down"
        case .netUploadFormat: return "%@ · ↑ %@ %@"
        case .languageLabel: return "Language"
        case .langSystem: return "System"
        case .hotkeySection: return "Hotkey"
        case .hotkeyBossKey: return "Show or hide bardesk"
        case .hotkeyTaken: return "Another app uses this shortcut. Choose a different one."
        case .hotkeyHint: return "Press ⌘, in bardesk or use the menu bar icon to open Settings."
        case .menuTips: return "Tips…"
        case .tipsTitle: return "Tips"
        case .agentTipPaste: return "Paste the prompt into the chat of your choice."
        case .agentTipPrompt: return "Do not quit or hide bardesk, turn off Keep on Top, or change the selected displays without my explicit permission. If bardesk is in the way, try operating the target window directly. If you still can’t continue, stop and explain why."
        case .agentTipHint: return "Copies text only. Nothing is sent."
        case .agentTipCopy: return "Copy Prompt"
        case .agentTipCopied: return "Copied"
        case .agentTipCopyFailed: return "Copy failed. Select the text above and copy it manually."
        case .unlockBarHint: return "Drag to move"
        case .displayFallback: return "Display"
        case .layoutLabel: return "Layout"
        case .layoutCustom: return "Custom"
        case .scaleLabel: return "Scale"
        case .autoScale: return "Auto (100%)"
        case .reorderStart: return "Reorder"
        case .reorderDone: return "Done"
        case .gridOverflow: return "Outside the grid, not shown: %@"
        case .motionSection: return "Motion"
        case .motionStill: return "Still"
        case .motionSubtle: return "Subtle"
        case .motionShader: return "Shader"
        case .motionVideo: return "Video"
        case .motionLevelStill: return "Still"
        case .motionLevelSubtle: return "CA 60fps"
        case .motionLevelShader: return "Metal 24fps"
        case .motionSpeed: return "Animation speed"
        case .motionSpeedSlow: return "Slow"
        case .motionSpeedNormal: return "Normal"
        case .motionSpeedFast: return "Fast"
        case .dimmingLabel: return "Background dimming"
        case .dimmingLighter: return "Lighter"
        case .dimmingDarker: return "Darker"
        case .videoChoose: return "Choose Video…"
        case .videoClear: return "Clear Video"
        case .videoNone: return "No video selected; the theme image is shown."
        case .videoHint: return "Loops silently. A short video works best."
        case .videoUnplayable: return "This video can't be played (%@); the theme image is shown. Choose another one."
        case .videoLoopNote: return "Video loop"
        case .prefsPerDisplayNote: return "Remembered per display"
        case .prefsCanvasSection: return "Canvas size & anchor"
        case .gridLayoutLabel: return "Grid (columns × rows)"
        case .canvasAnchorHint: return "Dock inside the screen by anchor and offset"
        case .motionThemeSection: return "Dynamic theme background"
        case .motionStatusFormat: return "%@ on"
        case .customMediaCard: return "+ Custom image / video"
        case .customVideoTitle: return "Custom video"
        case .clearCustomImage: return "Clear custom image"
        case .guardSection: return "Power guardrails"
        case .guardBody: return "Hidden or locked: rendering pauses. On low power: falls back to still."
        case .slideshowSection: return "Auto-switch backgrounds"
        case .menuAutoSwitch: return "Auto-switch"
        case .galleryAll: return "All"
        case .galleryNew: return "New"
        case .galleryLandscape: return "Scenery"
        case .gallerySky: return "Sky"
        case .galleryArt: return "Art"
        case .gallerySearch: return "Search wallpapers"
        case .galleryNoResults: return "No matching wallpapers"
        case .galleryReset: return "Reset filters"
        case .galleryPrevious: return "Previous page"
        case .galleryNext: return "Next page"
        case .galleryCurrent: return "Current · %@"
        case .galleryReveal: return "Show current wallpaper"
        case .galleryRotation: return "Edit rotation"
        case .galleryCount: return "%d of %d selected"
        case .gallerySelectAll: return "Select all"
        case .galleryClear: return "Clear all"
        case .galleryCancel: return "Cancel"
        case .galleryReplace: return "Replace…"
        case .galleryClearSearch: return "Clear search"
        case .galleryRotationAll: return "All %d"
        case .galleryRotationCount: return "%d selected"
        case .previewApply: return "Set wallpaper"
        case .previewInUse: return "In use"
        case .previewPin: return "Pin wallpaper"
        case .previewPrevious: return "Previous wallpaper"
        case .previewNext: return "Next wallpaper"
        case .previewPause: return "Pause preview"
        case .previewPlay: return "Play preview"
        case .previewStartRotation: return "Start rotation"
        case .previewLabel: return "Preview"
        case .previewUnavailable: return "Still preview"
        case .previewImageFailed: return "Unable to load image. Choose another image."
        case .previewAdd: return "Add to rotation"
        case .previewRemove: return "Remove from rotation"
        case .slideshowOrder: return "Order"
        case .slideshowSequential: return "Sequential"
        case .slideshowShuffle: return "Shuffle"
        case .slideshowCustom: return "Custom interval"
        case .slideshowCustomSeconds: return "Every (seconds)"
        case .slideshowTransitionDuration: return "Transition duration"
        case .slideshowTransitionHint: return "Still images crossfade smoothly; set 0 seconds for an instant switch."
        case .slideshowTransitionSecondsFormat: return "%.1f s"
        case .slideshowOff: return "Off"
        case .slideshow15m: return "Every 15 minutes"
        case .slideshow30m: return "Every 30 minutes"
        case .slideshow1h: return "Every hour"
        case .slideshowOnWake: return "On wake"
        case .slideshowThemes: return "Themes in rotation"
        case .slideshowAllHint: return "With nothing checked, all built-in wallpapers of this type rotate."
        case .demotedLowPower: return "On low power: switched to \"%@\" until power is connected."
        case .demotedReduceMotion: return "Reduce Motion is on: switched to \"%@\"."
        case .demotedNoShader: return "The shader can't be compiled on this Mac: switched to \"%@\"."
        case .updateSection: return "Software Update"
        case .includeAlphaUpdates: return "Include Alpha releases"
        case .includeAlphaHint: return "Alpha builds may be unstable. When off, only newer stable releases are offered, even on Alpha."
        case .updateInstallAlphaPrompt: return "This is an Alpha build. bardesk will restart if you install it."
        case .updateKeepAlphaPrompt: return "You’ll switch to a stable build and still receive Alpha updates."
        case .autoCheckUpdates: return "Check for updates automatically"
        case .checkNow: return "Check Now…"
        case .checkingUpdate: return "Checking…"
        case .upToDate: return "Up to date (%@)"
        case .updateCheckFailed: return "Check failed: %@"
        case .lastCheckedNever: return "Never"
        case .lastCheckedAt: return "Last checked: %@"
        case .lastCheckedFailed: return "Last check failed at %@ (%@)"
        case .updateWindowTitle: return "Update bardesk"
        case .updateVersionFormat: return "Version %@"
        case .releaseNotes: return "Release Notes"
        case .updateSizeFormat: return "%.1f MB"
        case .updateDownloadAndInstall: return "Download and Install"
        case .updateLater: return "Later"
        case .updateStageDownloading: return "Downloading %@"
        case .updateStageVerifying: return "Verifying…"
        case .updateStageInstalling: return "Installing; the app will restart…"
        case .updateReadOnlyHint: return "bardesk is in a read-only location. Move it to the Applications folder before updating."
        case .updateFailed: return "Update failed: %@"
        case .updateCurrentVersion: return "Current version %@"
        case .updateFoundFormat: return "Version %@ is available"
        case .updateFoundStableFormat: return "Stable release %@ is available"
        case .updateOpenButton: return "Update…"
        case .updateClose: return "Close"
        case .updateRetry: return "Check Again"
        case .updateErrorTitle: return "Couldn't complete the update"
        case .updateLatestTitle: return "You're up to date"
        case .updateLatestAlpha: return "No newer stable or Alpha release is available."
        case .updateLatestStable: return "No newer stable release is available."
        case .updateChannelAlpha: return "Checking for stable and Alpha releases"
        case .updateChannelStable: return "Checking for stable releases only"
        case .updateChannelUnknown: return "Update channel unavailable"
        case .updateInstallPrompt: return "bardesk will restart after installation."
        case .updateInstallStablePrompt: return "Installing switches to stable releases. Future updates will follow the stable channel."
        case .updateNotesEmpty: return "No release notes were provided for this version."
        case .updateFailChecksum: return "The checksum doesn't match; the download may be incomplete. Try again later."
        case .updateFailArchive: return "The update archive can't be extracted."
        case .updateFailBundle: return "The update isn't a valid bardesk app."
        case .updateFailVersion: return "The version inside the update doesn't match the release."
        case .updateFailSignature: return "The update failed code signature verification, so it was not installed."
        case .updateFailNoAsset: return "This release has no usable update package (zip and checksum)."
        case .updateFailAccessDenied: return "GitHub rejected the update request. Try again later or check your network and proxy settings."
        case .updateFailRateLimited: return "GitHub temporarily limited update checks. Try again later."
        case .updateFailRateLimitedRetry: return "GitHub temporarily limited update checks. Try again in about %@ minutes."
        case .updateFailNetwork: return "Network error: %@"
        case .updateFailGeneric: return "The update didn't finish: %@"
        }
    }
}

// MARK: - 环境值

private struct L10nKeyEnvironment: EnvironmentKey {
    static let defaultValue = L10nTable(lang: .zhHans)
}

extension EnvironmentValues {
    /// 当前界面语言查表器（由根视图根据 AppSettings 下发）
    var l10n: L10nTable {
        get { self[L10nKeyEnvironment.self] }
        set { self[L10nKeyEnvironment.self] = newValue }
    }
}

extension NetworkState {
    /// 用户看到的状态文字
    func title(_ t: L10nTable) -> String {
        switch (self, t.lang) {
        case (.detecting, .zhHans): return "正在检测"
        case (.detecting, .en): return "Detecting"
        case (.connected(.wifi), .zhHans): return "Wi-Fi 已连接"
        case (.connected(.wifi), .en): return "Wi-Fi connected"
        case (.connected(.wired), .zhHans): return "有线已连接"
        case (.connected(.wired), .en): return "Ethernet connected"
        case (.connected(.cellular), .zhHans): return "蜂窝已连接"
        case (.connected(.cellular), .en): return "Cellular connected"
        case (.connected(.other), .zhHans): return "网络已连接"
        case (.connected(.other), .en): return "Connected"
        case (.waiting, .zhHans): return "等待连接"
        case (.waiting, .en): return "Waiting for connection"
        case (.disconnected, .zhHans): return "未连接"
        case (.disconnected, .en): return "Not connected"
        }
    }

    /// 实时流量看板注解的前缀：只说连接类型，不带「已连接」（设计稿写的是「有线以太网 · 实时双通道」）
    func kindTitle(_ t: L10nTable) -> String {
        switch (self, t.lang) {
        case (.connected(.wired), .zhHans): return "有线以太网"
        case (.connected(.wired), .en): return "Ethernet"
        case (.connected(.wifi), _): return "Wi-Fi"
        case (.connected(.cellular), .zhHans): return "蜂窝网络"
        case (.connected(.cellular), .en): return "Cellular"
        case (.connected(.other), .zhHans): return "网络"
        case (.connected(.other), .en): return "Network"
        default: return title(t)
        }
    }

    /// 紧凑连接类型简称（用于流量看板角标）
    func shortLabel(_ t: L10nTable) -> String {
        switch (self, t.lang) {
        case (.detecting, .zhHans): return "检测中"
        case (.detecting, .en): return "Detecting"
        case (.connected(.wifi), _): return "Wi-Fi"
        case (.connected(.wired), .zhHans): return "有线"
        case (.connected(.wired), .en): return "Ethernet"
        case (.connected(.cellular), .zhHans): return "蜂窝"
        case (.connected(.cellular), .en): return "Cellular"
        case (.connected(.other), .zhHans): return "网络"
        case (.connected(.other), .en): return "Network"
        case (.waiting, .zhHans): return "等待"
        case (.waiting, .en): return "Waiting"
        case (.disconnected, .zhHans): return "未连接"
        case (.disconnected, .en): return "Offline"
        }
    }
}

extension LayoutMode {
    func title(_ t: L10nTable) -> String {
        switch self {
        case .auto: return t.t(.layoutAuto)
        case .compact: return t.t(.layoutCompact)
        case .regular: return t.t(.layoutRegular)
        }
    }
}

extension Skin {
    func title(_ t: L10nTable) -> String {
        switch self {
        case .dial: return t.t(.skinDial)
        case .matrix: return t.t(.skinMatrix)
        }
    }
}

extension BackgroundTheme {
    func title(_ t: L10nTable) -> String {
        switch self {
        case .solid: return t.t(.themeSolid)
        case .auroraSoft: return t.t(.themeAuroraSoft)
        case .aurora: return t.t(.themeAurora)
        case .synthwave: return t.t(.themeSynthwave)
        case .chrome: return t.t(.themeChrome)
        case .nebula: return t.t(.themeNebula)
        case .abyss: return t.t(.themeAbyss)
        case .datastream: return t.t(.themeDatastream)
        case .solarCorona: return t.t(.themeSolarCorona)
        case .cyberNight: return t.t(.themeCyberNight)
        case .arcticGlacier: return t.t(.themeArcticGlacier)
        case .amethystDust: return t.t(.themeAmethystDust)
        case .jadeMist: return t.t(.themeJadeMist)
        case .pineInlet: return t.t(.themePineInlet)
        case .redCanyon: return t.t(.themeRedCanyon)
        case .quietLanes: return t.t(.themeQuietLanes)
        case .blueHour: return t.t(.themeBlueHour)
        case .teaTerraces: return t.t(.themeTeaTerraces)
        case .silkDusk: return t.t(.themeSilkDusk)
        case .tidalSand: return t.t(.themeTidalSand)
        case .copperInk: return t.t(.themeCopperInk)
        case .customImage: return t.t(.themeCustomImage)
        }
    }
}

extension NetworkDisplayPreference {
    func title(_ t: L10nTable) -> String {
        switch self {
        case .auto: return t.t(.networkAuto)
        case .statusOnly: return t.t(.networkStatusOnly)
        }
    }
}

extension SlideshowInterval {
    func title(_ t: L10nTable) -> String {
        switch self {
        case .off: return t.t(.slideshowOff)
        case .minutes15: return t.t(.slideshow15m)
        case .minutes30: return t.t(.slideshow30m)
        case .hourly: return t.t(.slideshow1h)
        case .custom: return t.t(.slideshowCustom)
        case .onWake: return t.t(.slideshowOnWake)
        }
    }
}

extension BackgroundMotion {
    func title(_ t: L10nTable) -> String {
        switch self {
        case .still: return t.t(.motionStill)
        case .subtle: return t.t(.motionSubtle)
        case .shader: return t.t(.motionShader)
        case .video: return t.t(.motionVideo)
        }
    }
}


extension WallpaperKind {
    func title(_ t: L10nTable) -> String {
        t.t(self == .dynamic ? .backgroundDynamic : .backgroundStill)
    }
}

extension DynamicWallpaper {
    func title(_ t: L10nTable) -> String {
        switch self {
        case .aurora: return t.t(.dynamicAurora)
        case .corona: return t.t(.dynamicCorona)
        case .ocean: return t.t(.dynamicOcean)
        case .mist: return t.t(.dynamicMist)
        case .koi: return t.t(.dynamicKoi)
        case .drive: return t.t(.dynamicDrive)
        case .prism: return t.t(.dynamicPrism)
        case .dune: return t.t(.dynamicDune)
        case .beacon: return t.t(.dynamicBeacon)
        case .cosmos: return t.t(.dynamicCosmos)
        }
    }
}
