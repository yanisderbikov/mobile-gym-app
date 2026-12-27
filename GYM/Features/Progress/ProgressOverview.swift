import Foundation

/// Everything the progress tab shows about finished workouts: the three totals and the history rows
/// grouped by month. Built once per body evaluation of `ProgressScreen`; rows only receive ready values.
struct ProgressOverview {
    /// One finished workout in the history list.
    struct SessionRow: Identifiable, Hashable {
        let id: UUID
        let title: String
        /// When the workout was finished.
        let date: Date
        let duration: TimeInterval
        let doneSets: Int
        let volumeKg: Double
        /// Only complexes were done: there are no sets and weights to show.
        let isComplexOnly: Bool
    }

    struct Month: Identifiable {
        /// year × 100 + month, e.g. 202612.
        let id: Int
        /// "Декабрь 2026".
        let title: String
        var rows: [SessionRow]
    }

    private(set) var workoutsCount = 0
    /// Workouts finished during the last 30 days.
    private(set) var recentCount = 0
    private(set) var totalVolumeKg = 0.0
    /// Newest month first, newest workout first inside a month.
    private(set) var months: [Month] = []

    /// Month captions are only useful when the history spans more than one month.
    var showsMonthTitles: Bool { months.count > 1 }

    /// - Parameter today: start of the current day.
    init(store: AppStore, today: Date, calendar: Calendar = .current) {
        let history = store.history
        let bodyWeight = store.profile?.weightKg
        let cutoff = calendar.date(byAdding: .day, value: -30, to: today) ?? today.addingTimeInterval(-30 * 86_400)
        let monthFormatter = ProgressDates.formatter("LLLL yyyy", calendar: calendar)
        var monthIndex: [Int: Int] = [:]

        workoutsCount = history.count
        for session in history {
            // Same engine as `store.summary(for:)`, but with an empty history: totals are identical and the
            // record search (a walk over the whole history for every session) is skipped.
            let summary = StatsEngine.summary(
                for: session,
                history: [],
                bodyWeightKg: bodyWeight,
                isBodyweight: { store.isBodyweight($0) },
                now: today
            )
            let date = session.finishedAt ?? session.startedAt
            let row = SessionRow(
                id: session.id,
                title: session.title,
                date: date,
                duration: summary.duration,
                doneSets: summary.doneSets,
                volumeKg: summary.volumeKg,
                isComplexOnly: summary.isComplexOnly
            )

            totalVolumeKg += summary.volumeKg
            if date >= cutoff { recentCount += 1 }

            let parts = calendar.dateComponents([.year, .month], from: date)
            let key = (parts.year ?? 0) * 100 + (parts.month ?? 0)
            if let index = monthIndex[key] {
                months[index].rows.append(row)
            } else {
                monthIndex[key] = months.count
                months.append(Month(id: key, title: ProgressDates.monthTitle(date, formatter: monthFormatter), rows: [row]))
            }
        }
    }
}

/// Date texts used only by the progress screens.
enum ProgressDates {
    static func formatter(_ format: String, calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }

    /// "Декабрь 2026". `formatter` must use the "LLLL yyyy" format.
    static func monthTitle(_ date: Date, formatter: DateFormatter) -> String {
        let text = formatter.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "19 декабря, 18:05 – 18:57"; the year is added when it is not the current one.
    static func sessionRange(start: Date, end: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: now)
        // Non-breaking spaces (and a word joiner after the dash, which otherwise still allows a break):
        // when the line has to wrap it breaks after the comma, not inside the date or the time range.
        let day = formatter(sameYear ? "d MMMM" : "d MMMM yyyy", calendar: calendar)
            .string(from: start)
            .replacingOccurrences(of: " ", with: "\u{00A0}")
        let time = formatter("HH:mm", calendar: calendar)
        var text = "\(day), \(time.string(from: start))"
        if let end {
            text += "\u{00A0}–\u{2060}\u{00A0}\(time.string(from: end))"
        }
        return text
    }
}
