import SwiftUI

/// 剩余时长与表针都来自同一页的快照，复用翻页和刷新计时，无需单独唤醒。
struct QuotaCountdown: Equatable {
    let date: Date
    let first: Int
    let firstUnit: String
    let second: Int?
    let secondUnit: String
    let weekday: String
    let absolute: String
    let title: String
    let handMinutes: Int

    var text: String {
        "\(first)\(firstUnit)" + (second.map { " \($0)\(secondUnit)" } ?? "")
    }

    init?(date: Date, now: Date, zh: Bool, periodEnd: Bool, calendar: Calendar = .autoupdatingCurrent) {
        guard let minutes = Int(exactly: ceil(date.timeIntervalSince(now) / 60)), minutes > 0 else { return nil }
        self.date = date
        if minutes >= 1440 {
            first = minutes / 1440
            firstUnit = zh ? "天" : "d"
            second = minutes / 60 % 24
            secondUnit = zh ? "小时" : "h"
        } else if minutes >= 60 {
            first = minutes / 60
            firstUnit = zh ? "小时" : "h"
            second = minutes % 60
            secondUnit = zh ? "分" : "m"
        } else {
            first = minutes
            firstUnit = zh ? "分钟" : "m"
            second = nil
            secondUnit = ""
        }
        let parts = calendar.dateComponents([.month, .day, .hour, .minute, .weekday], from: date)
        guard let month = parts.month, let day = parts.day, let hour = parts.hour, let minute = parts.minute,
              let index = parts.weekday, (1...7).contains(index) else { return nil }
        let names = zh ? ["周日", "周一", "周二", "周三", "周四", "周五", "周六"] : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        weekday = names[index - 1]
        handMinutes = hour * 60 + minute
        let stamp = String(format: "%02d/%02d %02d:%02d", month, day, hour, minute)
        title = periodEnd ? (zh ? "距离结束" : "Time to end") : (zh ? "距离重置" : "Time to reset")
        absolute = zh ? stamp + (periodEnd ? " 结束" : " 重置") : (periodEnd ? "Ends " : "Reset ") + stamp
    }
}

extension QuotaPresentation {
    /// 落单时只为明确的单一周期显示倒计时。未触发、时间缺失或过期时保留原状态。
    var resetCountdown: QuotaCountdown? {
        guard let reading = page.reading else { return nil }
        let windows = [reading.session, reading.week, reading.monthTotal, reading.monthCode,
                       reading.daily, reading.cycle].compactMap { $0 }
        let date: Date?
        if let money = reading.money {
            guard windows.isEmpty, money.paid == nil || money.granted == nil else { return nil }
            date = money.reset
        } else {
            guard windows.count == 1, let window = windows.first, !window.inactive else { return nil }
            date = window.reset
        }
        guard let date else { return nil }
        return QuotaCountdown(date: date, now: page.now, zh: zh, periodEnd: reading.source == .mimoPlan)
    }
}

struct QuotaCountdownDigits: View {
    let countdown: QuotaCountdown
    let matrix: Bool
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(String(countdown.first)).font(number)
            Text(countdown.firstUnit)
            if let second = countdown.second {
                Text(String(second)).font(number).padding(.leading, 3)
                Text(countdown.secondUnit)
            }
        }
        .font(SkinText.zh(size * 0.34, .medium))
        .foregroundStyle(matrix ? MatrixPalette.clockWhite : Theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(countdown.text)
    }

    private var number: Font { matrix ? SkinText.matrixNumber(size) : SkinText.dialNumber(size) }
}

struct QuotaResetDial: View {
    let countdown: QuotaCountdown
    let digits: CGFloat
    let spacing: CGFloat
    private typealias Ink = DialV2Palette

    var body: some View {
        VStack(spacing: spacing) {
            GeometryReader { geo in
                let size = geo.size
                face(max(1, min(190, size.width * 0.8, size.height - 21)))
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .bottom) {
                        Text(countdown.title).font(SkinText.zh(14, .medium)).foregroundStyle(Ink.label)
                    }
            }
            QuotaCountdownDigits(countdown: countdown, matrix: false, size: digits)
                .frame(height: digits * 1.12)
            Text(countdown.absolute).font(SkinText.zh(14, .medium)).monospacedDigit().foregroundStyle(Ink.label)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
    }

    private func face(_ d: CGFloat) -> some View {
        ZStack {
            Circle().fill(Ink.faceFill).overlay(Circle().stroke(Ink.faceStroke)).padding(d * 0.024)
            ClockMarks(major: false).stroke(Ink.tickMinor, lineWidth: 1)
            ClockMarks(major: true).stroke(Ink.tickMajor, lineWidth: 1.9)
            // 星期和指针都表示重置时刻。避开朝上的指针，保证星期可读。
            Text(countdown.weekday).font(SkinText.zh(d * 0.088, .semibold)).foregroundStyle(Ink.label)
                .offset(y: weekdayOffset * d)
            Capsule().fill(Theme.text).frame(width: d * 0.039, height: d * 0.267)
                .offset(y: -d * 0.105).rotationEffect(.degrees(Double(countdown.handMinutes % 720) / 2))
            Capsule().fill(Theme.text).frame(width: d * 0.023, height: d * 0.392)
                .offset(y: -d * 0.16).rotationEffect(.degrees(Double(countdown.handMinutes % 60) * 6))
            Circle().fill(Theme.text).frame(width: d * 0.071, height: d * 0.071)
            Circle().fill(Ink.track).frame(width: d * 0.032, height: d * 0.032)
        }.frame(width: d, height: d).accessibilityHidden(true)
    }

    private var weekdayOffset: CGFloat {
        let minute = countdown.handMinutes % 60
        return minute < 7 || minute > 53 ? 0.31 : -0.31
    }

    private struct ClockMarks: Shape {
        let major: Bool
        func path(in rect: CGRect) -> Path {
            let d = min(rect.width, rect.height)
            var path = Path()
            for i in 0..<60 where (i % 5 == 0) == major {
                let radians = CGFloat(i) * .pi / 30
                func point(_ radius: CGFloat) -> CGPoint {
                    CGPoint(x: rect.midX + d * radius * sin(radians), y: rect.midY - d * radius * cos(radians))
                }
                path.move(to: point(0.447))
                path.addLine(to: point(major ? 0.395 : 0.425))
            }
            return path
        }
    }
}
