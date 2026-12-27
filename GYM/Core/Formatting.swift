import Foundation

/// Text formatting shared by every screen. All user-facing copy is Russian.
enum Fmt {
    // MARK: Numbers

    /// "30", "32,5", "1,25" — no trailing zeros, comma as decimal separator.
    static func weight(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let scaled = (value * 100).rounded()
        // Far beyond any real weight a Double has no fraction left, and `Int(_:)` would trap past `Int.max`.
        guard scaled.isFinite, abs(scaled) < 1e15 else { return String(format: "%.0f", value) }
        let rounded = scaled / 100
        if rounded == rounded.rounded() {
            return String(Int(rounded))
        }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text.replacingOccurrences(of: ".", with: ",")
    }

    /// Parses "32,5" / "32.5" / " 40 ". Returns `nil` for empty, negative or malformed input.
    static func parseDecimal(_ text: String) -> Double? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        // Plain decimal notation only: `Double("1e3")`, `Double("0x10")` and `Double("+5")` would parse too.
        guard !cleaned.isEmpty, cleaned.allSatisfy({ isDigit($0) || $0 == "." }),
              let value = Double(cleaned), value.isFinite, value >= 0 else { return nil }
        return value
    }

    static func parseInt(_ text: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.allSatisfy(isDigit), let value = Int(cleaned), value >= 0 else { return nil }
        return value
    }

    private static func isDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }

    /// Whole non-negative number for the time formatters. `Int(_:)` traps on NaN, infinity and huge values.
    private static func wholeNumber(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(max(value, 0), 1e15))
    }

    // MARK: Plurals

    /// Russian plural form: `plural(3, "подход", "подхода", "подходов")` → "подхода".
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let value = abs(n % 100)   // not `abs(n) % 100`: that traps for `Int.min`
        let last = value % 10
        if value > 10 && value < 20 { return many }
        if last == 1 { return one }
        if last >= 2 && last <= 4 { return few }
        return many
    }

    static func sets(_ n: Int) -> String { "\(n) \(plural(n, "подход", "подхода", "подходов"))" }
    static func exercises(_ n: Int) -> String { "\(n) \(plural(n, "упражнение", "упражнения", "упражнений"))" }
    static func reps(_ n: Int) -> String { "\(n) \(plural(n, "повторение", "повторения", "повторений"))" }
    static func workouts(_ n: Int) -> String { "\(n) \(plural(n, "тренировка", "тренировки", "тренировок"))" }

    // MARK: Sets

    /// Weight part of a set: "30 кг"; for bodyweight exercises "Свой вес" or "+10 кг".
    static func weightLabel(_ weight: Double, bodyweight: Bool) -> String {
        if bodyweight {
            return weight > 0 ? "+\(Fmt.weight(weight)) кг" : "Свой вес"
        }
        return "\(Fmt.weight(weight)) кг"
    }

    /// Repetitions of one set: "10", "60 с", "до отказа", "14 (до отказа)".
    static func repsLabel(_ spec: SetSpec, timed: Bool = false) -> String {
        let count = timed ? "\(spec.reps) с" : "\(spec.reps)"
        guard spec.toFailure else { return count }
        return spec.reps > 0 ? "\(count) (до отказа)" : "до отказа"
    }

    /// "30 кг × 10", "Свой вес × 12", "+10 кг × до отказа", "12 кг × 10 на каждую ногу", "Комплекс".
    static func setLine(_ spec: SetSpec, _ style: ExerciseStyle) -> String {
        if style.options.isComplex { return "Комплекс" }
        let line = "\(weightLabel(spec.weight, bodyweight: style.bodyweight)) × \(repsLabel(spec, timed: style.timed))"
        return style.options.perSide ? "\(line) \(style.side)" : line
    }

    static func setLine(_ spec: SetSpec, bodyweight: Bool) -> String {
        setLine(spec, ExerciseStyle(bodyweight: bodyweight))
    }

    /// One-line summary of an exercise plan for list rows:
    /// "30 кг × 10 · 3 подхода", "30 кг × 10, до отказа · 3 подхода", or "30–40 кг · 3 подхода" when the weights differ.
    static func planSummary(_ sets: [SetSpec], _ style: ExerciseStyle) -> String {
        if style.options.isComplex { return "Комплекс" }
        guard let first = sets.first else { return "Нет подходов" }
        let count = Fmt.sets(sets.count)
        if sets.allSatisfy({ $0 == first }) {
            return "\(setLine(first, style)) · \(count)"
        }
        let weights = sets.map(\.weight)
        let low = weights.min() ?? 0
        let high = weights.max() ?? 0
        if low == high {
            let known = sets.map(\.reps).filter { $0 > 0 }
            var parts: [String] = []
            if let least = known.min(), let most = known.max() {
                parts.append((least == most ? "\(least)" : "\(least)–\(most)") + (style.timed ? " с" : ""))
            }
            if sets.contains(where: \.toFailure) { parts.append("до отказа") }
            let side = style.options.perSide ? " \(style.side)" : ""
            return "\(weightLabel(low, bodyweight: style.bodyweight)) × \(parts.joined(separator: ", "))\(side) · \(count)"
        }
        if style.bodyweight {
            return "до +\(weight(high)) кг · \(count)"
        }
        return "\(weight(low))–\(weight(high)) кг · \(count)"
    }

    static func planSummary(_ sets: [SetSpec], bodyweight: Bool) -> String {
        planSummary(sets, ExerciseStyle(bodyweight: bodyweight))
    }

    // MARK: Time

    /// "10:27" or "1:05:12".
    static func duration(_ seconds: TimeInterval) -> String {
        let total = wholeNumber(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    /// "45 мин", "1 ч 5 мин" — for summaries and history.
    static func durationWords(_ seconds: TimeInterval) -> String {
        let minutes = wholeNumber((seconds / 60).rounded())
        if minutes < 1 { return "меньше минуты" }
        if minutes < 60 { return "\(minutes) мин" }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h) ч" : "\(h) ч \(m) мин"
    }

    /// "Сегодня", "Вчера", "3 дня назад", otherwise "12 дек" / "12 дек 2025".
    static func relativeDay(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let startOfDate = calendar.startOfDay(for: date)
        let startOfNow = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: startOfDate, to: startOfNow).day ?? 0
        switch days {
        case 0: return "Сегодня"
        case 1: return "Вчера"
        case 2...6: return "\(days) \(plural(days, "день", "дня", "дней")) назад"
        default: return shortDate(date, now: now, calendar: calendar)
        }
    }

    /// "12 дек" in the current year, "12 дек 2025" otherwise.
    static func shortDate(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        formatter.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
        return formatter.string(from: date).replacingOccurrences(of: ".", with: "")
    }

    // MARK: Volume

    /// Lifted volume: "850 кг", "12,4 т".
    static func volume(_ kg: Double) -> String {
        guard kg.isFinite, kg > 0 else { return "0 кг" }
        // Compare the rounded value, so 999,6 кг reads "1 т" like 1000 кг does and never "1000 кг".
        let wholeKg = kg.rounded()
        if wholeKg < 1000 {
            return "\(Int(wholeKg)) кг"
        }
        let tons = (kg / 100).rounded() / 10
        if tons == tons.rounded() {
            return String(format: "%.0f", tons) + " т"
        }
        return String(format: "%.1f", tons).replacingOccurrences(of: ".", with: ",") + " т"
    }
}
