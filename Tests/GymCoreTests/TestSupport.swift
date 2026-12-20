import XCTest
@testable import GymCore

// MARK: - Built-in exercise ids the tests rely on

enum Ex {
    static let squat = "squat-barbell"
    static let legPress = "leg-press"
    static let rdl = "romanian-deadlift"
    static let bench = "bench-press"
    static let latPulldown = "lat-pulldown"
    /// Bodyweight exercise: the stored weight is additional weight.
    static let pullUp = "pull-up"
}

// MARK: - Clock

/// Injectable clock: `AppStore(persistence:now:)` reads `now` on every call.
final class TestClock {
    var now: Date

    init(_ secondsSince1970: TimeInterval = 1_800_000_000) {
        now = Date(timeIntervalSince1970: secondsSince1970)
    }

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

// MARK: - Store environment

struct TestEnv {
    let store: AppStore
    let persistence: MemoryPersistence
    let clock: TestClock

    /// A second store on the same storage, as after an app relaunch.
    func reloaded() -> AppStore {
        AppStore(persistence: persistence, now: { [clock] in clock.now })
    }
}

func makeEnv(
    onboarded: Bool = true,
    profile: UserProfile = UserProfile(gender: .male, weightKg: 80, heightCm: 180),
    persistence: MemoryPersistence = MemoryPersistence()
) -> TestEnv {
    let clock = TestClock()
    let store = AppStore(persistence: persistence, now: { clock.now })
    if onboarded {
        store.completeOnboarding(profile)
    }
    return TestEnv(store: store, persistence: persistence, clock: clock)
}

// MARK: - Specs

func spec(_ weight: Double, _ reps: Int) -> SetSpec {
    SetSpec(weight: weight, reps: reps)
}

func specs(_ count: Int, _ weight: Double, _ reps: Int) -> [SetSpec] {
    [SetSpec](repeating: SetSpec(weight: weight, reps: reps), count: count)
}

// MARK: - Pure session builders

let sessionStart = Date(timeIntervalSince1970: 1_800_000_000)

/// A fresh, not started session with the given exercises.
func makeSession(_ exercises: [(String, [SetSpec])], title: String = "Тренировка ног") -> WorkoutSession {
    WorkoutSession(
        workoutID: UUID(),
        title: title,
        startedAt: sessionStart,
        exercises: exercises.map { id, sets in
            SessionExercise(exerciseID: id, sets: sets.map { SessionSet($0) })
        }
    )
}

/// Three exercises with `sets` straight sets each: squat 100×5, leg press 140×12, Romanian deadlift 60×10.
func makeLegSession(sets: Int = 2) -> WorkoutSession {
    makeSession([
        (Ex.squat, specs(sets, 100, 5)),
        (Ex.legPress, specs(sets, 140, 12)),
        (Ex.rdl, specs(sets, 60, 10)),
    ])
}

/// A finished session for history and statistics tests. `done` sets are completed in order, `undone` are left.
func finishedSession(
    id: UUID = UUID(),
    workoutID: UUID? = nil,
    title: String = "Тренировка",
    start: Date,
    minutes: Double = 45,
    exercises: [(id: String, done: [SetSpec], undone: [SetSpec])]
) -> WorkoutSession {
    var order = 0
    let sessionExercises = exercises.map { item -> SessionExercise in
        var sets: [SessionSet] = []
        for spec in item.done {
            sets.append(SessionSet(
                weight: spec.weight,
                reps: spec.reps,
                completedAt: start.addingTimeInterval(Double(order + 1) * 60),
                doneOrder: order
            ))
            order += 1
        }
        sets.append(contentsOf: item.undone.map { SessionSet($0) })
        return SessionExercise(exerciseID: item.id, sets: sets)
    }
    var session = WorkoutSession(
        id: id,
        workoutID: workoutID,
        title: title,
        startedAt: start,
        finishedAt: start.addingTimeInterval(minutes * 60),
        exercises: sessionExercises,
        completionCounter: order
    )
    session.cursorExerciseID = nil
    return session
}

/// Shorthand for a finished session in which every listed set was completed.
func finishedSession(
    id: UUID = UUID(),
    workoutID: UUID? = nil,
    start: Date,
    minutes: Double = 45,
    done exercises: [(String, [SetSpec])]
) -> WorkoutSession {
    finishedSession(
        id: id,
        workoutID: workoutID,
        start: start,
        minutes: minutes,
        exercises: exercises.map { (id: $0.0, done: $0.1, undone: []) }
    )
}

// MARK: - Session inspection

extension WorkoutSession {
    /// Weight/reps of the sets of the exercise at `index`.
    func specs(at index: Int) -> [SetSpec] {
        exercises[index].sets.map(\.spec)
    }

    /// Done flags of every set, per exercise.
    var doneMap: [[Bool]] {
        exercises.map { $0.sets.map(\.isDone) }
    }

    var exerciseIDs: [String] {
        exercises.map(\.exerciseID)
    }

    /// Presses ">" `count` times; every completion is stamped a minute after the previous one.
    mutating func complete(_ count: Int, from date: Date = sessionStart) {
        for _ in 0..<count {
            completeCurrentSet(at: date.addingTimeInterval(Double(completionCounter + 1) * 60))
        }
    }
}

extension AppStore {
    /// Presses ">" `count` times, advancing the clock by a minute before each press.
    func complete(_ count: Int, clock: TestClock) {
        for _ in 0..<count {
            clock.advance(60)
            completeCurrentSet()
        }
    }

    /// Completes every remaining set of the running session.
    func completeAll(clock: TestClock) {
        var guardCounter = 0
        while let session = activeSession, session.currentPosition != nil, guardCounter < 1_000 {
            clock.advance(60)
            completeCurrentSet()
            guardCounter += 1
        }
    }

    /// Makes the plan of an exercise `count` straight sets of `weight` × `reps` through the public editing API.
    func setPlan(_ exerciseID: String, count: Int, weight: Double, reps: Int) {
        setPlan(exerciseID, to: [SetSpec](repeating: SetSpec(weight: weight, reps: reps), count: count))
    }

    /// Sets every planned set individually through the public editing API.
    /// Sets are edited top to bottom: an edit only ever propagates downwards, so each set ends with its own value.
    func setPlan(_ exerciseID: String, to specs: [SetSpec]) {
        precondition(!specs.isEmpty)
        while plan(for: exerciseID).count < specs.count {
            addPlanSet(exerciseID: exerciseID)
        }
        while plan(for: exerciseID).count > specs.count, let last = plan(for: exerciseID).last {
            removePlanSet(exerciseID: exerciseID, setID: last.id)
        }
        for (index, spec) in specs.enumerated() {
            let id = plan(for: exerciseID)[index].id
            updatePlanSet(exerciseID: exerciseID, setID: id, weight: spec.weight, reps: spec.reps)
        }
        precondition(planSpecs(for: exerciseID) == specs, "setPlan helper failed")
    }
}

// MARK: - Deterministic random numbers for the randomized tests

/// SplitMix64: tiny, deterministic, good enough to shuffle user actions.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
