import SwiftUI

/// Copy shared by the active workout screens.
enum SessionText {
    /// "5 из 10 подходов". The noun follows the total: "1 из 1 подхода", "3 из 21 подхода".
    static func setsOutOf(_ done: Int, _ total: Int) -> String {
        "\(done) из \(total) \(Fmt.plural(total, "подхода", "подходов", "подходов"))"
    }

    /// How much of the workout is done. A workout of complexes only has no sets to count.
    static func progress(_ session: WorkoutSession) -> String {
        guard !session.exercises.isEmpty, session.exercises.allSatisfy(\.options.isComplex) else {
            return setsOutOf(session.doneSets, session.totalSets)
        }
        let total = session.totalSets
        return "\(session.doneSets) из \(total) \(Fmt.plural(total, "комплекса", "комплексов", "комплексов"))"
    }

    /// "вчера в 19:55".
    static func moment(_ date: Date) -> String {
        "\(Fmt.relativeDay(date).lowercased()) в \(date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ru_RU"))))"
    }

    /// Values of the sets of one exercise without the set count:
    /// "30 кг × 10", "30–40 кг", "Свой вес × 8–12".
    static func setValues(_ sets: [SetSpec], _ style: ExerciseStyle) -> String {
        let summary = Fmt.planSummary(sets, style)
        let countSuffix = " · \(Fmt.sets(sets.count))"
        guard summary.hasSuffix(countSuffix) else { return summary }
        return String(summary.dropLast(countSuffix.count))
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
