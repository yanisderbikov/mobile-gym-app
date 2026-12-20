import SwiftUI

/// Visual theme. Men get a strict black-and-white look, women get pastel pink.
/// Screens never hardcode colours: they read `@Environment(\.theme)`.
struct Theme: Equatable {
    let gender: Gender
    /// The theme forces its colour scheme, the system light/dark setting is ignored.
    let colorScheme: ColorScheme

    /// Screen background.
    let background: Color
    /// Cards and rows.
    let surface: Color
    /// Raised or pressed surfaces: the bottom panel, input boxes, chips.
    let surfaceRaised: Color
    /// Hairline border of cards.
    let stroke: Color
    /// Border of the highlighted (current) card.
    let strokeStrong: Color

    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color

    /// Fill of primary actions (big buttons, the ">" button).
    let accent: Color
    /// Content drawn on top of `accent`.
    let onAccent: Color
    /// Soft tinted fill: selected chips, the current exercise row.
    let accentSoft: Color
    /// Tint for system controls, links, icons.
    let tint: Color
    /// "Done" check marks.
    let positive: Color
    let destructive: Color

    let fontDesign: Font.Design
    /// The male theme sets headings in caps like on the paper sketch.
    let uppercaseHeadings: Bool

    static func forGender(_ gender: Gender) -> Theme {
        gender == .female ? .female : .male
    }

    /// Black and white.
    static let male = Theme(
        gender: .male,
        colorScheme: .dark,
        background: Color(hex: 0x000000),
        surface: Color(hex: 0x161616),
        surfaceRaised: Color(hex: 0x242424),
        stroke: Color.white.opacity(0.12),
        strokeStrong: Color.white,
        textPrimary: Color.white,
        textSecondary: Color(hex: 0xA6A6A6),
        textTertiary: Color(hex: 0x6E6E6E),
        accent: Color.white,
        onAccent: Color.black,
        accentSoft: Color.white.opacity(0.10),
        tint: Color.white,
        positive: Color.white,
        // The icon and the confirmation dialog carry the meaning, not a colour.
        destructive: Color(hex: 0x8E8E8E),
        fontDesign: .default,
        uppercaseHeadings: true
    )

    /// Pastel pink.
    static let female = Theme(
        gender: .female,
        colorScheme: .light,
        background: Color(hex: 0xFFF3F6),
        surface: Color(hex: 0xFFFFFF),
        surfaceRaised: Color(hex: 0xFFE4EC),
        stroke: Color(hex: 0xF6CFDB),
        strokeStrong: Color(hex: 0xE58AA8),
        textPrimary: Color(hex: 0x4A2437),
        textSecondary: Color(hex: 0x7D5868),
        textTertiary: Color(hex: 0x8C6677),
        accent: Color(hex: 0xF7A9C1),
        onAccent: Color(hex: 0x4A1F33),
        accentSoft: Color(hex: 0xFFE0EA),
        tint: Color(hex: 0xC24C78),
        positive: Color(hex: 0xD45C88),
        destructive: Color(hex: 0xC93A4B),
        fontDesign: .rounded,
        uppercaseHeadings: false
    )

    /// Applies the theme's heading capitalisation.
    func heading(_ text: String) -> String {
        uppercaseHeadings ? text.uppercased() : text
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.male
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Layout constants shared by all screens.
enum Metrics {
    static let screenPadding: CGFloat = 16
    static let cardRadius: CGFloat = 18
    static let controlRadius: CGFloat = 14
    static let cardPadding: CGFloat = 16
    static let rowSpacing: CGFloat = 10
    /// Minimum comfortable tap target.
    static let minTap: CGFloat = 44
    static let primaryButtonHeight: CGFloat = 56
}
