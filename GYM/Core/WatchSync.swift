import Foundation

struct WatchPlan: Codable, Identifiable {
    var id: UUID
    var name: String
    var exercises: [String]
    var restSeconds = 120
}

struct WatchSnapshot: Codable {
    var revision = 0
    var receipts: [UUID: Int] = [:]
    var plans: [WatchPlan] = []
    var names: [String: String] = [:]
    var targets: [String: [SetSpec]] = [:]
    var previous: [String: [SetSpec?]] = [:]
    var active: WorkoutSession?

    func start(_ plan: WatchPlan) -> WorkoutSession {
        let exercises = plan.exercises.map { id in
            SessionExercise(exerciseID: id, sets: (targets[id] ?? []).map(SessionSet.init))
        }
        return WorkoutSession(workoutID: plan.id, title: plan.name, startedAt: Date(), exercises: exercises)
    }
}

enum WatchAction: Codable {
    case start(WorkoutSession)
    case restDuration(UUID, Int)
    case select(UUID)
    case edit(UUID, weight: Double?, reps: Int?)
    case mark(UUID, done: Bool, date: Date)
    case skipRest(Date)
    case finish(Date)

    func apply(to session: inout WorkoutSession) {
        switch self {
        case .select(let id):
            guard let exercise = session.exercises.first(where: { $0.sets.contains { $0.id == id && !$0.isDone } }) else { return }
            session.cursorExerciseID = exercise.id
            session.selectedSetID = id
        case let .edit(id, weight, reps):
            guard let exercise = session.exercises.first(where: { $0.sets.contains { $0.id == id } }) else { return }
            session.updateSet(exerciseID: exercise.id, setID: id, weight: weight, reps: reps, propagate: false)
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
        case .skipRest(let date): session.restSkippedThrough = date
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
                for exercise in active.exercises where exercise.isStarted {
                    result.previous[exercise.exerciseID] = exercise.sets.map { $0.isDone ? $0.spec : nil }
                    if exercise.updatesPlan { result.targets[exercise.exerciseID] = exercise.sets.map(\.spec) }
                }
                result.active = nil
            } else {
                command.action.apply(to: &active)
                result.active = active
            }
        }
        return result
    }
}
