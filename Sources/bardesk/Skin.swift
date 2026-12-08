import Foundation

/// 皮肤：A 刻度台（仪表盘形态）/ B 点阵刻度（点阵与刻度形态）。与背景独立选择，按屏保存。
enum Skin: String, Codable, CaseIterable, Identifiable {
    case dial      // A
    case matrix    // B

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dial: return "A · 刻度台"
        case .matrix: return "B · 点阵刻度"
        }
    }
}
