import SwiftUI

enum Theme {
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let border = Color.primary.opacity(0.10)
    static let radius: CGFloat = 16
    static let good = Color.green, danger = Color.red, info = Color.blue
    static let upload = Color.purple
    static let download = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemCyan : UIColor(red: 0, green: 0.45, blue: 0.54, alpha: 1)
    })
    static let warning = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemYellow : UIColor(red: 0.62, green: 0.42, blue: 0, alpha: 1)
    })
    static let metric = Font.title2.bold().monospacedDigit()
    static let caption = Font.caption.weight(.semibold).monospacedDigit()

    static func fill(_ color: Color) -> LinearGradient {
        LinearGradient(colors: [color.opacity(0.25), color.opacity(0.015)], startPoint: .top, endPoint: .bottom)
    }
}

extension View {
    func panel(accent: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        return padding(14).background(Theme.surface, in: shape)
            .overlay(shape.strokeBorder(accent ?? Theme.border, lineWidth: accent == nil ? 1 : 2))
    }

    func chip(_ color: Color) -> some View {
        font(Theme.caption).foregroundStyle(color).padding(.horizontal, 9).padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
    }
}
