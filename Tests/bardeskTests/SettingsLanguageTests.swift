import Foundation
import Testing
@testable import bardesk

@Suite("设置窗口语言")
struct SettingsLanguageTests {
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
