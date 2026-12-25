import Foundation
import Testing
@testable import bardesk

@Suite("额度双皮肤与加载状态")
struct QuotaPresentationTests {
    @Test("颜色按每个周期的真实剩余比例计算，阈值含边界，余额无分母时保持中性")
    func thresholds() {
        for (percent, tier) in [(0.0, 0), (20, 0), (20.01, 1), (40, 1), (40.01, 2), (100, 2)] {
            let window = QuotaWindow(percent: percent)
            #expect(QuotaPresentation.color(window, matrix: false) == [DialV2Palette.red, DialV2Palette.yellow, DialV2Palette.green][tier])
            #expect(QuotaPresentation.color(window, matrix: true) == [MatrixPalette.red, MatrixPalette.yellow, MatrixPalette.green][tier])
        }
        #expect(QuotaPresentation.color(nil, matrix: false) == Theme.text)
        #expect(QuotaPresentation.color(nil, matrix: true) == MatrixPalette.clockWhite)
    }

    @Test("TraeX 金额与补充分开，隐私模式两项均隐藏，单独补充没有百分比")
    func plan() {
        let amounts = QuotaPlanAmounts(currency: "USD", total: 800, used: 136, supplemental: 200)
        var prefs = QuotaPreferences(sources: [.traeX])
        func presentation() -> QuotaPresentation {
            .init(page: .make(preferences: prefs, index: 0, readings: [:]), zh: true)
        }
        #expect(presentation().plan(amounts) == "$664 / $800 · 补充 $200")
        let addon = QuotaReading(source: .traeX, fetchedAt: Date(), money: QuotaMoney(currency: "USD", total: 200))
        #expect(presentation().title(addon) == "补充余额")
        prefs.hideMoney = true
        #expect(presentation().plan(amounts) == "基础 •••• · 补充 ••••")
        #expect(presentation().title(addon) == "金额已隐藏")
    }

    @Test("仅临时错误显示自动重试，等待同步和认证分别展示")
    func placeholder() {
        func state(_ issue: QuotaIssue?, loading: Bool = false, retry: Bool = false) -> QuotaPresentation {
            let page = QuotaPage.make(preferences: .init(sources: [.codex]), index: 0, readings: [:],
                                      issues: issue.map { [.codex: $0] } ?? [:], loading: loading,
                                      retryAt: retry ? Date().addingTimeInterval(15) : nil)
            return .init(page: page, zh: true)
        }
        #expect(state(nil, loading: true).placeholder.title == "正在获取额度")
        #expect(state(.network, retry: true).placeholder.detail == "稍后自动重试")
        #expect(state(.signIn).placeholder.detail == nil)
        #expect(state(.waitingForClaude).placeholder.title == "等待首次更新")
        #expect(state(nil).percent(.init(percent: 0.6, approximate: true)) == "<1")
        #expect(state(nil).percent(.init(percent: 99.9)) == ">99")
    }

    @Test("GLM 同页双周期只在来源栏提示估算，刷新和失败时保留提示")
    func estimatesInHeader() {
        let now = Date()
        let window = QuotaWindow(percent: 99, approximate: true)
        let reading = QuotaReading(source: .zhipu, fetchedAt: now, session: window, week: window)
        func view(zh: Bool, loading: Bool = false, failed: Bool = false, retry: Bool = false) -> QuotaPresentation {
            let page = QuotaPage.make(preferences: .init(sources: [.zhipu]), index: 0, readings: [.zhipu: reading],
                                      issues: failed ? [.zhipu: .network] : [:], loading: loading,
                                      retryAt: retry ? now.addingTimeInterval(15) : nil, now: now)
            return .init(page: page, zh: zh)
        }
        #expect(view(zh: true).estimateCaption == "中国站 · 估算")
        #expect(view(zh: false).estimateCaption == "CN · Est.")
        #expect(view(zh: true).percent(window) == "99")
        #expect(view(zh: false).percent(window) == "99")
        #expect(view(zh: true).percent(.init(percent: 99.9, approximate: true)) == ">99")
        #expect(view(zh: true, loading: true).estimateCaption == "估算 · 刷新中")
        #expect(view(zh: false, failed: true).estimateCaption == "Est. · Stale")
        #expect(view(zh: true, failed: true, retry: true).estimateCaption == "估算 · 旧数据 · 自动重试")
    }

    @Test("混合来源只标估算读数，筛选单周期后以可见数据为准")
    func mixedPrecision() {
        let exact = QuotaWindow(percent: 42)
        let estimate = QuotaWindow(percent: 98, approximate: true)
        let reading = QuotaReading(source: .zai, fetchedAt: Date(), session: estimate, week: exact)
        var prefs = QuotaPreferences(sources: [.zai])
        func view(zh: Bool = true) -> QuotaPresentation {
            .init(page: .make(preferences: prefs, index: 0, readings: [.zai: reading]), zh: zh)
        }
        #expect(view().estimateCaption == nil)
        #expect(view().percent(exact) == "42")
        #expect(view().percent(estimate) == "约 98")
        #expect(view(zh: false).percent(estimate) == "Est. 98")
        prefs.periods[.zai] = .week
        #expect(view().estimateCaption == nil)
        prefs.periods[.zai] = .session
        #expect(view(zh: false).estimateCaption == "GLM Global · Est.")
        #expect(view().percent(estimate) == "98")
    }

    @Test("TraeX 登录脚本必须显式使用独立的账号目录")
    func isolatedLogin() throws {
        let exe = URL(fileURLWithPath: "/tmp/traex")
        #expect(throws: QuotaIssue.cliConfig) { try QuotaLogin.script(exe, source: .traeX) }
        let home = URL(fileURLWithPath: "/tmp/isolated-account")
        let script = try QuotaLogin.script(exe, source: .traeX, loginHome: home)
        #expect(script.contains("export TRAE_HOME='/tmp/isolated-account'"))
        #expect(script.contains("export TRAECLI_HOME='/tmp/isolated-account/cli'"))
        #expect(script.contains("exec '/tmp/traex' login --sso"))
    }
}
