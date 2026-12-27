import Foundation

/// What was done for one exercise in one finished session.
struct ExerciseStatPoint: Identifiable, Hashable {
    /// Session id.
    var id: UUID
    var date: Date
    /// Completed sets, in the order they were performed in the session.
    var sets: [SetSpec]
    /// How the exercise was recorded that day.
    var options = ExerciseOptions()

    var topWeight: Double { sets.map(\.weight).max() ?? 0 }
    var topReps: Int { sets.map(\.reps).max() ?? 0 }
    var totalReps: Int { sets.reduce(0) { $0 + $1.reps } }
    /// Σ weight × reps, without body weight.
    var volume: Double { sets.reduce(0) { $0 + $1.weight * Double($1.reps) } }
}

/// History of one exercise across all finished sessions.
struct ExerciseStats: Hashable {
    /// Oldest → newest.
    var points: [ExerciseStatPoint]

    static let empty = ExerciseStats(points: [])

    var isEmpty: Bool { points.isEmpty }
    var sessionsCount: Int { points.count }
    var last: ExerciseStatPoint? { points.last }

    /// Heaviest weight ever completed.
    var bestWeight: Double? { points.map(\.topWeight).max() }

    /// Heaviest set ever (ties → more reps).
    var bestSet: SetSpec? {
        points.flatMap(\.sets).max { a, b in
            a.weight != b.weight ? a.weight < b.weight : a.reps < b.reps
        }
    }

    /// Most reps in a single set (useful for bodyweight exercises).
    var bestReps: Int? { points.map(\.topReps).max() }

    /// Only ever recorded as a whole: there are no numbers to show, only how often it was done.
    var isComplexOnly: Bool { !points.isEmpty && points.allSatisfy(\.options.isComplex) }
}

/// A personal record set in a session.
struct SessionRecord: Identifiable, Hashable {
    enum Kind: Hashable {
        /// Heavier top weight than ever before.
        case weight
        /// More reps in one set than ever before (exercises done without added weight).
        case reps
    }

    var exerciseID: String
    var kind: Kind
    /// New best: kilograms for `.weight`, reps for `.reps`.
    var value: Double
    var previous: Double

    var id: String { exerciseID }
}

/// Totals of a finished session (summary screen and history).
struct SessionSummary: Identifiable, Hashable {
    var session: WorkoutSession
    var duration: TimeInterval
    var doneSets: Int
    var totalSets: Int
    var totalReps: Int
    /// Lifted volume in kg. Body weight is included for bodyweight exercises when it is known.
    var volumeKg: Double
    /// Exercises with at least one completed set.
    var exercisesDone: Int
    var records: [SessionRecord]

    var id: UUID { session.id }

    /// Nothing but complexes: there are no sets, reps or weights to sum up.
    var isComplexOnly: Bool {
        let done = session.exercises.filter(\.isStarted)
        return !done.isEmpty && done.allSatisfy(\.options.isComplex)
    }
}

enum StatsEngine {
    /// Builds the history of one exercise. `history` may be in any order.
    static func stats(for exerciseID: String, in history: [WorkoutSession]) -> ExerciseStats {
        var points: [ExerciseStatPoint] = []
        for session in history {
            // An exercise can sit in a session more than once (added again, swapped back): one point per session,
            // sets in the order they were really performed, whatever the order of the cards.
            let started = session.exercises.filter { $0.exerciseID == exerciseID && $0.isStarted }
            // Done both ways on one day: the sets say more.
            let measured = started.filter { !$0.options.isComplex }
            let cards = measured.isEmpty ? started : measured
            let sets = cards
                .flatMap(\.doneSets)
                .enumerated()
                .sorted { a, b in
                    let (first, second) = (a.element.doneOrder ?? 0, b.element.doneOrder ?? 0)
                    return first != second ? first < second : a.offset < b.offset
                }
                .map(\.element.spec)
            guard let first = cards.first else { continue }
            points.append(ExerciseStatPoint(
                id: session.id, date: session.finishedAt ?? session.startedAt, sets: sets, options: first.options
            ))
        }
        points.sort { $0.date < $1.date }
        return ExerciseStats(points: points)
    }

    /// Totals and records of `session`. Records compare against sessions in `history` that started earlier.
    static func summary(
        for session: WorkoutSession,
        history: [WorkoutSession],
        bodyWeightKg: Double?,
        isBodyweight: (String) -> Bool,
        now: Date
    ) -> SessionSummary {
        var totalReps = 0
        var volume = 0.0
        var exercisesDone = 0
        var performed: [String: [SetSpec]] = [:]
        var order: [String] = []

        for exercise in session.exercises {
            let done = exercise.doneSets.map(\.spec)
            guard !done.isEmpty else { continue }
            exercisesDone += 1
            if performed[exercise.exerciseID] == nil { order.append(exercise.exerciseID) }
            performed[exercise.exerciseID, default: []].append(contentsOf: done)
            // Seconds of a plank are neither repetitions nor lifted weight.
            guard !ExerciseCatalog.timedIDs.contains(exercise.exerciseID) else { continue }
            let extra = isBodyweight(exercise.exerciseID) ? (bodyWeightKg ?? 0) : 0
            for set in done {
                // The number was meant for each side, the work was done on both.
                let reps = exercise.options.perSide ? set.reps * 2 : set.reps
                totalReps += reps
                volume += (set.weight + extra) * Double(reps)
            }
        }

        let earlier = history.filter { $0.id != session.id && $0.startedAt < session.startedAt }
        var records: [SessionRecord] = []
        for exerciseID in order {
            guard let sets = performed[exerciseID] else { continue }
            var previous = stats(for: exerciseID, in: earlier)
            previous.points.removeAll(where: \.options.isComplex)
            guard !previous.isEmpty else { continue }
            let topWeight = sets.map(\.weight).max() ?? 0
            let previousWeight = previous.bestWeight ?? 0
            if topWeight > previousWeight {
                records.append(SessionRecord(exerciseID: exerciseID, kind: .weight, value: topWeight, previous: previousWeight))
            } else if topWeight == 0, previousWeight == 0 {
                let topReps = sets.map(\.reps).max() ?? 0
                let previousReps = previous.bestReps ?? 0
                // 0 means "to failure, not counted": nothing is known to have been beaten.
                if previousReps > 0, topReps > previousReps {
                    records.append(SessionRecord(exerciseID: exerciseID, kind: .reps, value: Double(topReps), previous: Double(previousReps)))
                }
            }
        }

        return SessionSummary(
            session: session,
            duration: session.duration(now: now),
            doneSets: session.doneSets,
            totalSets: session.totalSets,
            totalReps: totalReps,
            volumeKg: volume,
            exercisesDone: exercisesDone,
            records: records
        )
    }
}
