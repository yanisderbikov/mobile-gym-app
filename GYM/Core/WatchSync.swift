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
        var session = WorkoutSession(workoutID: plan.id, title: plan.name, startedAt: Date(), exercises: exercises)
        session.restSeconds = plan.restSeconds
        return session
    }

    func isBodyweight(_ exerciseID: String) -> Bool { bodyweight?.contains(exerciseID) == true }

    /// "60 кг × 10", "Свой вес × 12", "+10 кг × 8".
    func text(_ spec: SetSpec, _ exerciseID: String) -> String {
        guard isBodyweight(exerciseID) else { return "\(spec.weight.formatted()) кг × \(spec.reps)" }
        return (spec.weight > 0 ? "+\(spec.weight.formatted()) кг" : "Свой вес") + " × \(spec.reps)"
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
            session.updateSet(exerciseID: exercise.id, setID: id, weight: weight, reps: reps)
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
                for exercise in active.exercises where exercise.isStarted {
                    result.previous[exercise.exerciseID] = exercise.sets.map { $0.isDone ? $0.spec : nil }
                }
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
