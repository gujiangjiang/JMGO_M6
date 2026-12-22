import SwiftUI

/// 统一设计主题：颜色、间距、圆角、排版。
/// 遵循 iOS HIG + 本项目 M3 暗色色板（琥珀金主色）。
enum Design {
    // 圆角
    static let corner: CGFloat = 18
    static let buttonCorner: CGFloat = 22

    // 间距
    static let padSmall: CGFloat = 8
    static let pad: CGFloat = 16
    static let padLarge: CGFloat = 24

    // 主色（琥珀金，与 Android 版一致）
    static let accent = Color(red: 0.96, green: 0.72, blue: 0.38)
    static let accentSecondary = Color(red: 0.55, green: 0.80, blue: 0.78)

    // 排版
    static let title = Font.system(.title2, design: .rounded, weight: .semibold)
    static let headline = Font.system(.headline, design: .rounded, weight: .semibold)
    static let body = Font.system(.body, design: .rounded)
    static let caption = Font.system(.caption, design: .rounded)
}
