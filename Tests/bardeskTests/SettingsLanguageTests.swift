import AppKit
import Foundation
import Testing
@testable import bardesk

@Suite("设置窗口语言")
struct SettingsLanguageTests {
    @MainActor
    @Test("智能体提示只复制当前语言的正文，切换语言后替换旧内容")
    func copyAgentTip() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let state = TipsState()
        state.selected = .agent
        let zh = L10nTable(lang: .zhHans)
        let en = L10nTable(lang: .en)
        #expect(state.agentTipFeedback == nil)
        #expect(zh.t(.agentTipPrompt) != en.t(.agentTipPrompt))
        for table in [zh, en, zh] {
            state.copyAgentTip(table, to: pasteboard)
            #expect(state.agentTipFeedback == .agentTipCopied)
            #expect(pasteboard.pasteboardItems?.count == 1)
            #expect(pasteboard.string(forType: .string) == table.t(.agentTipPrompt))
        }
        state.selected = .back
        #expect(state.agentTipFeedback == nil)
    }

    @Test("技巧目录覆盖每个主题，中英文均有独立文案")
    func tipsContent() {
        let zh = L10nTable(lang: .zhHans)
        let en = L10nTable(lang: .en)
        #expect(TipTopic.groups.flatMap { $0 } == TipTopic.allCases)
        for preset in HotkeyService.presets {
            #expect(zh.tip(.back, hotkey: preset.label).intro.contains(preset.label))
            #expect(en.tip(.back, hotkey: preset.label).intro.contains(preset.label))
        }
        for index in TipTopic.groups.indices {
            #expect(!en.tipGroup(index).isEmpty)
            #expect(zh.tipGroup(index) != en.tipGroup(index))
        }
        for topic in TipTopic.allCases {
            let a = zh.tip(topic)
            let b = en.tip(topic)
            let items: [(String, String)] = [(a.short, b.short), (a.title, b.title), (a.intro, b.intro)]
                + (topic == .agent ? [] : [(a.first, b.first), (a.second, b.second)])
            for (chinese, english) in items {
                let hasChinese = chinese.unicodeScalars.contains(where: \.properties.isIdeographic)
                let hasUntranslatedText = english.unicodeScalars.contains(where: \.properties.isIdeographic)
                #expect(hasChinese)
                #expect(!english.isEmpty && !hasUntranslatedText)
            }
        }
    }

    @Test("仪表盘和双表盘示例使用当前语言的独立截图")
    func tipsScreenshots() throws {
        for shot in TipScreenshot.allCases {
            let zh = shot.resource(in: L10nTable(lang: .zhHans))
            let en = shot.resource(in: L10nTable(lang: .en))
            #expect(zh.hasSuffix("-zh") && en.hasSuffix("-en"))
            let a = try #require(Resources.url(forResource: zh, withExtension: "png"))
            let b = try #require(Resources.url(forResource: en, withExtension: "png"))
            let data = try Data(contentsOf: a)
            let other = try Data(contentsOf: b)
            #expect(!data.isEmpty && !other.isEmpty && data != other)
        }
    }

    @Test("软件更新的日期使用当前界面语言，切换时保留原时间")
    func lastCheck() {
        let date = Date(timeIntervalSince1970: 1_735_819_200)
        let en = L10nTable(lang: .en)
        let zh = L10nTable(lang: .zhHans)
        #expect(en.lastCheckDate(date).contains("Jan"))
        #expect(zh.lastCheckDate(date).contains("月"))
        #expect(en.lastCheckDate(nil) == en.t(.lastCheckedNever))
        #expect(zh.lastCheckDate(nil) == zh.t(.lastCheckedNever))
    }

    @Test("英文的设置项、壁纸与额度来源不夹带中文")
    func englishLabels() {
        let table = L10nTable(lang: .en)
        let labels = L10nKey.allCases.map { table.t($0) }
            + QuotaSource.allCases.map { $0.displayName(false) }
            + WallpaperKind.allCases.flatMap { WallpaperItem.catalog($0).map { $0.title(table) } }
        let unexpected = labels.filter { $0.isEmpty || $0.unicodeScalars.contains(where: \.properties.isIdeographic) }
        #expect(unexpected.isEmpty)
    }
}
