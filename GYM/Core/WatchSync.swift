import Foundation

struct WatchPlan: Codable, Identifiable {
    var id: UUID
    var name: String
    var exercises: [String]
    var restSeconds = 120
}

struct WatchSnapshot: Codable {
    var revision = 0
    /// Identifies the data of the phone. After a reinstall the revisions start again from zero.
    var storeID: UUID?
    /// Exercises done with the body weight: their weight is an addition to it.
    var bodyweight: Set<String>?
    /// How the sets of each exercise are put into words. Missing in snapshots of older phone apps.
    var styles: [String: ExerciseStyle]?
    var receipts: [UUID: Int] = [:]
    var plans: [WatchPlan] = []
    var names: [String: String] = [:]
    var targets: [String: [SetSpec]] = [:]
    var previous: [String: [SetSpec?]] = [:]
    /// How those sets were recorded that day.
    var previousOptions: [String: ExerciseOptions]?
    var active: WorkoutSession?

    func start(_ plan: WatchPlan) -> WorkoutSession {
        let exercises = plan.exercises.map { id in
            SessionExercise.planned(id, targets[id] ?? [], styles?[id]?.options ?? ExerciseOptions())
        }
        var session = WorkoutSession(workoutID: plan.id, title: plan.name, startedAt: Date(), exercises: exercises)
        session.restSeconds = plan.restSeconds
        return session
    }

    /// Takes a performed exercise as "last time". A complex has no numbers to compare with.
    mutating func remember(_ card: SessionExercise) {
        guard card.isStarted, !card.options.isComplex else { return }
        previous[card.exerciseID] = card.sets.map { $0.isDone ? $0.spec : nil }
        previousOptions = (previousOptions ?? [:]).merging([card.exerciseID: card.options]) { $1 }
    }

    func style(_ exerciseID: String) -> ExerciseStyle {
        styles?[exerciseID] ?? ExerciseStyle(bodyweight: bodyweight?.contains(exerciseID) == true)
    }

    /// Style of an exercise as it is recorded in the running workout.
    func style(of card: SessionExercise) -> ExerciseStyle {
        var style = style(card.exerciseID)
        style.options = card.options
        return style
    }
}

enum WatchAction: Codable {
    case start(WorkoutSession)
    case restDuration(UUID, Int)
    case select(UUID)
    /// `follows`: the next sets with the same old value change too. Missing in commands of older watch apps, which
    /// sent every step of the crown: passing other values on the way would drag the sets that have them.
    case edit(UUID, weight: Double?, reps: Int?, follows: Bool? = nil)
    case mark(UUID, done: Bool, date: Date)
    case skipRest(Date)
    case finish(Date)

    func apply(to session: inout WorkoutSession) {
        switch self {
        case .select(let id):
            guard let exercise = session.exercises.first(where: { $0.sets.contains { $0.id == id && !$0.isDone } }) else { return }
            session.cursorExerciseID = exercise.id
            session.selectedSetID = id
        case let .edit(id, weight, reps, follows):
            guard let exercise = session.exercises.first(where: { $0.sets.contains { $0.id == id } }) else { return }
            session.updateSet(exerciseID: exercise.id, setID: id, weight: weight, reps: reps, propagate: follows == true)
        case let .mark(id, done, date):
            for e in session.exercises.indices {
                guard let s = session.exercises[e].sets.firstIndex(where: { $0.id == id }) else { continue }
                guard session.exercises[e].sets[s].isDone != done else { return }
                session.cursorExerciseID = session.exercises[e].id
                session.selectedSetID = id
                if done {
                    session.completeCurrentSet(at: date)
                } else {
                    session.exercises[e].sets[s].completedAt = nil
                    session.exercises[e].sets[s].doneOrder = nil
                }
                return
            }
        case .skipRest(let date):
            // A command delivered late must not bring back a rest that was skipped later on the phone.
            session.restSkippedThrough = max(session.restSkippedThrough ?? .distantPast, date)
        case .start, .finish, .restDuration: break
        }
    }
}

struct WatchCommand: Codable {
    let sequence: Int
    let sessionID: UUID
    let action: WatchAction
}

struct WatchQueue: Codable {
    var source = UUID()
    var sequence = 0
    var pending: [WatchCommand] = []

    mutating func append(_ action: WatchAction, sessionID: UUID) {
        sequence += 1
        pending.append(WatchCommand(sequence: sequence, sessionID: sessionID, action: action))
    }

    // Replay only unacknowledged changes over the latest phone state.
    func projected(_ snapshot: WatchSnapshot) -> WatchSnapshot {
        var result = snapshot
        for command in pending {
            if case let .restDuration(id, seconds) = command.action {
                if let index = result.plans.firstIndex(where: { $0.id == id }) {
                    result.plans[index].restSeconds = seconds
                }
                continue
            }
            if case .start(let session) = command.action {
                result.active = session
            }
            guard var active = result.active, active.id == command.sessionID else { continue }
            if case .finish = command.action {
                active.exercises.forEach { result.remember($0) }
                let targets = result.targets
                result.targets.merge(active.rememberedSets { targets[$0] ?? [] }) { $1 }
                result.active = nil
            } else {
                command.action.apply(to: &active)
                result.active = active
            }
        }
        return result
    }
}
