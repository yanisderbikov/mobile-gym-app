import SwiftUI

/// Copy shared by the active workout screens.
enum SessionText {
    /// "5 из 10 подходов". The noun follows the total: "1 из 1 подхода", "3 из 21 подхода".
    static func setsOutOf(_ done: Int, _ total: Int) -> String {
        "\(done) из \(total) \(Fmt.plural(total, "подхода", "подходов", "подходов"))"
    }

    /// Values of the sets of one exercise without the set count:
    /// "30 кг × 10", "30–40 кг", "Свой вес × 8–12".
    static func setValues(_ sets: [SetSpec], bodyweight: Bool) -> String {
        let summary = Fmt.planSummary(sets, bodyweight: bodyweight)
        let countSuffix = " · \(Fmt.sets(sets.count))"
        guard summary.hasSuffix(countSuffix) else { return summary }
        return String(summary.dropLast(countSuffix.count))
    }

    /// "12 раз", "3 раза".
    static func times(_ n: Int) -> String {
        "\(n) \(Fmt.plural(n, "раз", "раза", "раз"))"
    }
}

/// Animations of the active workout screens.
enum SessionMotion {
    /// Panel and list changes: short, so the screen never lags behind a tap.
    static let quick = Animation.easeInOut(duration: 0.2)
}

extension View {
    /// Sheets opened from the full-screen cover get the theme re-applied explicitly:
    /// tint and colour scheme do not reliably cross a presentation boundary.
    func sessionSheetTheme(_ theme: Theme) -> some View {
        self
            .environment(\.theme, theme)
            .tint(theme.tint)
            .fontDesign(theme.fontDesign)
            .preferredColorScheme(theme.colorScheme)
    }
}
