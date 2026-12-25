import SwiftUI

/// 两套皮肤共用同一份读数语义。各周期按自己的剩余比例着色，缺少分母的余额保持中性。
struct QuotaPresentation {
    let page: QuotaPage
    let zh: Bool

    static func color(_ window: QuotaWindow?, matrix: Bool) -> Color {
        guard let value = window?.percent, value.isFinite else {
            return matrix ? MatrixPalette.clockWhite : Theme.text
        }
        let percent = Int(min(100, max(0, value)).rounded(.up))
        return matrix ? MatrixPalette.batteryColor(percent) : DialV2Palette.battery(percent)
    }

    /// 积分独立于周期额度，不附货币符号或重置时间。隐藏金额时不向视图传递原值。
    var credits: (label: String, value: String)? {
        guard page.source == .codex, let reading = page.reading, reading.primaryWindow != nil,
              let balance = reading.codexCredits else { return nil }
        let label = zh ? "剩余积分" : "Credits left"
        if page.preferences.hideMoney { return (label, "••••") }
        if balance > 0, balance < Decimal(1) / 100 { return (label, "<0.01") }
        let value = balance.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(0...2)))
        return (label, value)
    }

    /// 只取成功读数的时间，失败重试和翻页不能让缓存看起来更新过。
    var lastRead: (label: String, stamp: String)? {
        guard let date = page.reading?.fetchedAt else { return nil }
        let calendar = Calendar.autoupdatingCurrent
        var stamp = time(date)
        if !calendar.isDate(date, inSameDayAs: page.now) {
            let day = calendar.dateComponents([.month, .day], from: date)
            stamp = String(format: "%02d/%02d ", day.month ?? 0, day.day ?? 0) + stamp
        }
        return (zh ? "\(stamp) 更新" : "Updated \(stamp)", stamp)
    }

    // 同一来源当前显示的周期全部是估算时，只在该来源的标题处说明一次。
    var isEstimate: Bool {
        guard let r = page.reading, r.primaryWindow?.approximate == true else { return false }
        return [r.session, r.week, r.monthCode, r.monthTotal, r.daily, r.cycle]
            .allSatisfy { $0?.approximate != false }
    }

    var estimateCaption: String? {
        guard isEstimate else { return nil }
        let mark = zh ? "估算" : "Est."
        if page.loading { return zh ? "估算 · 刷新中" : "Est. · Refreshing" }
        if page.failed {
            if page.retryAt != nil { return zh ? "估算 · 旧数据 · 自动重试" : "Est. · Stale · Auto retry" }
            return zh ? "估算 · 旧数据" : "Est. · Stale"
        }
        return subtitle.isEmpty ? mark : subtitle + " · " + mark
    }

    var captionHelp: String {
        let caption = estimateCaption ?? subtitle
        guard page.failed, let lastRead else { return caption }
        return [subtitle, lastRead.label].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var subtitle: String {
        guard let source = page.source else { return "" }
        switch source {
        case .minimax, .moonshot, .zhipu: return zh ? "中国站" : "CN"
        case .minimaxGlobal, .moonshotGlobal: return zh ? "国际站" : "Global"
        case .zai: return zh ? "GLM 国际站" : "GLM Global"
        case .tencent: return zh ? "通用 Token Plan" : "Token Plan"
        case .tencentHY: return zh ? "混元 Token Plan" : "HY Plan"
        case .openrouter: return zh ? "免费模型" : "Free"
        case .openrouterBudget: return zh ? "密钥预算" : "Key budget"
        default: return source.subtitle == "AI" ? "" : source.subtitle
        }
    }

    var placeholder: (title: String, detail: String?) {
        if page.source == nil { return (zh ? "请在设置中添加额度来源" : "Add a source in Settings", nil) }
        if page.loading { return (zh ? "正在获取额度" : "Fetching quota", zh ? "已自动开始查询" : "Connecting automatically") }
        if page.reading != nil { return (zh ? "暂无该周期数据" : "Period unavailable", nil) }
        if page.issue == .waitingForClaude {
            return (zh ? "等待首次更新" : "Waiting for data", zh ? "等待 Claude Code 状态栏同步" : "Waiting for Claude Code status line")
        }
        if page.retryAt != nil {
            let title: String
            switch page.issue {
            case .network: title = zh ? "网络连接失败" : "Connection failed"
            case .timeout: title = zh ? "查询超时" : "Request timed out"
            case .rateLimited: title = zh ? "查询过于频繁" : "Rate limited"
            default: title = zh ? "暂时无法查询" : "Temporarily unavailable"
            }
            return (title, zh ? "稍后自动重试" : "Retrying automatically")
        }
        if page.failed { return ((page.issue ?? .unavailable).message(zh), nil) }
        return (zh ? "暂无数据" : "No data", nil)
    }

    func plan(_ amounts: QuotaPlanAmounts) -> String {
        let prefix = amounts.currency == "USD" ? "$" : amounts.currency == "CNY" ? "¥" : amounts.currency
        func compact(_ n: Decimal) -> String {
            prefix + n.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...2)))
        }
        let hidden = page.preferences.hideMoney
        let base = hidden ? (zh ? "基础 ••••" : "Base ••••")
            : "\(compact(max(0, amounts.total - amounts.used))) / \(compact(amounts.total))"
        guard let supplemental = amounts.supplemental else { return base }
        return base + (zh ? " · 补充 " : " · Add-on ") + (hidden ? "••••" : compact(supplemental))
    }

    func footer(_ reading: QuotaReading) -> String {
        if let date = reading.money?.reset { return resetTime(date) }
        if reading.money != nil || (reading.cycle != nil && reading.cycle?.reset == nil) {
            let updated = time(reading.fetchedAt)
            return zh ? "\(updated) 更新" : "Updated \(updated)"
        }
        return reading.primaryWindow.map { reset($0) } ?? "—"
    }

    /// 圆盘内只放数字，单位移至下方标题；点阵和短行保留完整单位。
    func counts(_ reading: QuotaReading, includeUnit: Bool = true) -> String {
        guard let remaining = reading.remaining else { return "" }
        let format = IntegerFormatStyle<Int>.number.locale(L10nTable(lang: zh ? .zhHans : .en).locale)
        let values = remaining.formatted(format) + (reading.limit.map { " / " + $0.formatted(format) } ?? "")
        guard includeUnit else { return values }
        let unit = reading.source.countUnit(zh)
        return values + " " + (zh ? unit : unit.lowercased())
    }

    func title(_ reading: QuotaReading) -> String {
        if let money = reading.money {
            if page.preferences.hideMoney { return zh ? "金额已隐藏" : "Amount hidden" }
            if money.available == false { return zh ? "账户不可用" : "Unavailable" }
            switch reading.source {
            case .traeX: return zh ? "补充余额" : "Add-on balance"
            case .openrouterBudget: return zh ? "密钥预算剩余" : "Key budget left"
            case .vercel: return zh ? "团队余额" : "Team balance"
            default: return zh ? "可用余额" : "Balance"
            }
        }
        if reading.planAmounts != nil { return zh ? "基础额度剩余" : "Base quota left" }
        if reading.cycle != nil {
            if reading.source.isTencent { return zh ? "套餐总额度剩余" : "Plan total left" }
            if reading.remaining != nil { return zh ? "本期\(reading.source.countUnit(true))剩余" : "\(reading.source.countUnit(false)) left" }
            return zh ? "本期剩余" : "Period left"
        }
        if reading.monthTotal != nil { return zh ? "月度总额剩余" : "Monthly total left" }
        if reading.monthCode != nil { return zh ? "月度代码剩余" : "Monthly code left" }
        if reading.week != nil { return zh ? "周额度剩余" : "Weekly quota left" }
        if reading.daily != nil {
            if reading.remaining != nil {
                let unit = reading.source.countUnit(zh)
                return zh ? (reading.source == .huggingface ? "今日剩余秒数" : "今日剩余\(unit)") : "\(unit) left today"
            }
            return zh ? "今日剩余" : "Left today"
        }
        return zh ? "5 小时剩余" : "5h left"
    }

    func percent(_ window: QuotaWindow) -> String {
        let value = window.percent
        if value > 0 && value < 1 { return "<1" }
        if value > 99 && value < 100 { return ">99" }
        let formatted = String(format: "%.0f", value)
        // 精确值和估算值混排时只标记对应读数，边界值保留单一的不等号。
        guard window.approximate, !isEstimate else { return formatted }
        return (zh ? "约 " : "Est. ") + formatted
    }

    func amount(_ value: Decimal) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(2)))
    }

    func time(_ date: Date) -> String {
        let time = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }

    func reset(_ window: QuotaWindow, brief: Bool = false) -> String {
        if window.inactive { return zh ? "未触发" : "Inactive" }
        guard let date = window.reset else { return zh ? "重置时间未知" : "No reset time" }
        return resetTime(date, brief: brief, periodEnd: page.source == .mimoPlan)
    }

    private func resetTime(_ date: Date, brief: Bool = false, periodEnd: Bool = false) -> String {
        let seconds = date.timeIntervalSince(page.now)
        if seconds <= 0 { return zh ? "待刷新" : "Awaiting refresh" }
        if page.preferences.countdown {
            guard let minutes = Int(exactly: ceil(seconds / 60)) else { return "—" }
            let remaining: String
            if minutes >= 1440 {
                remaining = "\(minutes / 1440)d \(minutes / 60 % 24)h"
            } else if minutes >= 60 {
                remaining = "\(minutes / 60)h \(minutes % 60)m"
            } else {
                remaining = "\(minutes)m"
            }
            if periodEnd { return zh ? "\(remaining) 后结束" : "Ends in \(remaining)" }
            return zh ? "\(remaining) 后重置" : "In \(remaining)"
        }
        let calendar = Calendar.autoupdatingCurrent
        let time = time(date)
        let reset = periodEnd ? (zh ? "\(time) 结束" : "Ends \(time)") : (zh ? "\(time) 重置" : "Reset \(time)")
        if calendar.isDate(date, inSameDayAs: page.now) { return reset }
        let components = calendar.dateComponents([.month, .day], from: date)
        let day = String(format: "%02d/%02d", components.month ?? 0, components.day ?? 0)
        if brief {
            if calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: page.now) ?? page.now) {
                return zh ? "明天 \(reset)" : "Tomorrow \(time)"
            }
            return "\(day) \(time)"
        }
        if zh { return "\(day) \(reset)" }
        return (periodEnd ? "Ends " : "Reset ") + day + " " + time
    }
}
