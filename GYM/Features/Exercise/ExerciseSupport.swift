import SwiftUI

/// Text helpers of the exercise feature (search, names, compact set descriptions).
enum ExerciseText {
    private static let russian = Locale(identifier: "ru_RU")

    /// Lowercased form without diacritics used for searching: "Жим лёжа" → "жим лежа".
    static func searchKey(_ text: String) -> String {
        text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: russian)
            .lowercased()
            .replacingOccurrences(of: "ё", with: "е")
    }

    /// Words of a search query. Every word has to be found for an exercise to match.
    static func searchTokens(_ query: String) -> [String] {
        searchKey(query)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    /// Matches the name first of all; the muscle group and the equipment also count,
    /// so "спина" or "гантели" find something useful.
    static func matches(_ exercise: ExerciseDef, tokens: [String]) -> Bool {
        guard !tokens.isEmpty else { return true }
        let haystack = searchKey("\(exercise.name) \(exercise.muscle.title) \(exercise.equipment.title)")
        return tokens.allSatisfy { haystack.contains($0) }
    }

    /// Same clean-up the store applies to names: single spaces, limited length.
    static func cleanName(_ name: String) -> String {
        let collapsed = name
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return String(collapsed.prefix(Limits.maxNameLength))
    }

    static func isSameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    static func sortedByName(_ exercises: [ExerciseDef]) -> [ExerciseDef] {
        exercises.sorted {
            $0.name.compare($1.name, options: [.caseInsensitive], range: nil, locale: russian) == .orderedAscending
        }
    }

    /// "Грудь · Штанга", "Пресс · Комплекс".
    static func meta(_ exercise: ExerciseDef, isComplex: Bool = false) -> String {
        if isComplex { return exercise.muscle == .other ? "Комплекс" : "\(exercise.muscle.title) · Комплекс" }
        let (muscle, equipment) = (exercise.muscle.title, exercise.equipment.title)
        return muscle == equipment ? muscle : "\(muscle) · \(equipment)"
    }

    static func isUniform(_ sets: [SetSpec]) -> Bool {
        guard let first = sets.first else { return true }
        return sets.allSatisfy { $0 == first }
    }

    /// Glues the words of one value together ("80 кг × 8") so a line never breaks in the middle of it.
    static func unbreakable(_ text: String) -> String {
        text.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// `Fmt.planSummary` that only wraps between its parts: "80 кг × 8" · "4 подхода".
    static func planSummary(_ sets: [SetSpec], _ style: ExerciseStyle) -> String {
        Fmt.planSummary(sets, style)
            .components(separatedBy: " · ")
            .map(unbreakable)
            .joined(separator: " · ")
    }

    /// Compact description of performed sets:
    /// "80 кг × 8 · 4 подхода" when they are equal, "80 кг × 8, 8, 6" when only the reps differ,
    /// otherwise every set: "60 кг × 10 / 70 кг × 8".
    static func setsDetail(_ sets: [SetSpec], _ style: ExerciseStyle) -> String {
        guard let first = sets.first else { return "Нет подходов" }
        if isUniform(sets) || style.options.isComplex {
            return planSummary(sets, style)
        }
        if sets.allSatisfy({ $0.weight == first.weight }) {
            let reps = sets.map { Fmt.repsLabel($0, timed: style.timed) }
            let head = unbreakable("\(Fmt.weightLabel(first.weight, bodyweight: style.bodyweight)) × \(reps[0])")
            let line = ([head] + reps.dropFirst().map(unbreakable)).joined(separator: ", ")
            return style.options.perSide ? "\(line) \(style.side)" : line
        }
        return sets
            .map { unbreakable(Fmt.setLine($0, style)) }
            .joined(separator: " / ")
    }
}

extension View {
    /// Sheets are separate presentations: repeat the app chrome so they look exactly like the screen below.
    func exerciseSheetChrome(theme: Theme, store: AppStore) -> some View {
        self
            .environment(store)
            .environment(\.theme, theme)
            .environment(\.locale, Locale(identifier: "ru_RU"))
            .tint(theme.tint)
            .fontDesign(theme.fontDesign)
            .preferredColorScheme(theme.colorScheme)
    }
}
