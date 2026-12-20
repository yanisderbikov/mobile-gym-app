import Foundation

// MARK: - Session models

struct SessionSet: Codable, Identifiable, Hashable {
    var id: UUID
    var weight: Double
    var reps: Int
    /// Wall-clock time the set was completed.
    var completedAt: Date?
    /// Monotonic completion index inside the session. `nil` = not done. Drives "undo".
    var doneOrder: Int?

    init(id: UUID = UUID(), weight: Double, reps: Int, completedAt: Date? = nil, doneOrder: Int? = nil) {
        self.id = id
        self.weight = weight
        self.reps = reps
        self.completedAt = completedAt
        self.doneOrder = doneOrder
    }

    init(_ spec: SetSpec) {
        self.init(weight: spec.weight, reps: spec.reps)
    }

    var isDone: Bool { doneOrder != nil }
    var spec: SetSpec { SetSpec(weight: weight, reps: reps) }
}

struct SessionExercise: Codable, Identifiable, Hashable {
    var id: UUID
    var exerciseID: String
    var sets: [SessionSet]
    /// `false` for the two halves of an exercise that was swapped mid-way: their set counts are
    /// accidental and must not overwrite the remembered plan.
    var updatesPlan: Bool
    /// The exercise this one replaced via "swap to analog" (informational).
    var replacedExerciseID: String?

    init(id: UUID = UUID(), exerciseID: String, sets: [SessionSet], updatesPlan: Bool = true, replacedExerciseID: String? = nil) {
        self.id = id
        self.exerciseID = exerciseID
        self.sets = sets
        self.updatesPlan = updatesPlan
        self.replacedExerciseID = replacedExerciseID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        exerciseID = try c.decode(String.self, forKey: .exerciseID)
        sets = try c.decodeIfPresent([SessionSet].self, forKey: .sets) ?? []
        updatesPlan = try c.decodeIfPresent(Bool.self, forKey: .updatesPlan) ?? true
        replacedExerciseID = try c.decodeIfPresent(String.self, forKey: .replacedExerciseID)
    }

    var doneCount: Int { sets.reduce(0) { $0 + ($1.isDone ? 1 : 0) } }
    var hasUndoneSets: Bool { sets.contains { !$0.isDone } }
    var isStarted: Bool { sets.contains { $0.isDone } }
    var isCompleted: Bool { !sets.isEmpty && !hasUndoneSets }
    var doneSets: [SessionSet] { sets.filter(\.isDone) }
}

enum ExerciseProgress: Equatable {
    /// Every set is completed.
    case done
    /// The exercise the user is on right now.
    case current
    /// Not finished and not current.
    case upcoming
}

struct SetPosition: Hashable {
    var exerciseIndex: Int
    var setIndex: Int
}

/// A workout being performed (or a finished record of one, when `finishedAt != nil`).
struct WorkoutSession: Codable, Identifiable, Hashable {
    var id: UUID
    /// Template this session was started from (the template may have been deleted since).
    var workoutID: UUID?
    var title: String
    var startedAt: Date
    var finishedAt: Date?
    var exercises: [SessionExercise]
    /// The exercise the user is on. Validated through `currentExerciseIndex`.
    var cursorExerciseID: UUID?
    var restSkippedThrough: Date?
    /// Rest between sets, copied from the workout: the workout may be deleted while the session runs.
    var restSeconds: Int?
    var selectedSetID: UUID?
    var completionCounter: Int

    init(
        id: UUID = UUID(),
        workoutID: UUID?,
        title: String,
        startedAt: Date,
        finishedAt: Date? = nil,
        exercises: [SessionExercise],
        cursorExerciseID: UUID? = nil,
        completionCounter: Int = 0
    ) {
        self.id = id
        self.workoutID = workoutID
        self.title = title
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.exercises = exercises
        self.cursorExerciseID = cursorExerciseID ?? exercises.first?.id
        self.completionCounter = completionCounter
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        workoutID = try c.decodeIfPresent(UUID.self, forKey: .workoutID)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Тренировка"
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        exercises = try c.decodeIfPresent([SessionExercise].self, forKey: .exercises) ?? []
        cursorExerciseID = try c.decodeIfPresent(UUID.self, forKey: .cursorExerciseID)
        restSkippedThrough = try c.decodeIfPresent(Date.self, forKey: .restSkippedThrough)
        restSeconds = try c.decodeIfPresent(Int.self, forKey: .restSeconds)
        selectedSetID = try c.decodeIfPresent(UUID.self, forKey: .selectedSetID)
        let maxOrder = exercises.flatMap(\.sets).compactMap(\.doneOrder).max() ?? -1
        completionCounter = max(try c.decodeIfPresent(Int.self, forKey: .completionCounter) ?? 0, maxOrder + 1)
    }
}

// MARK: - Derived state

extension WorkoutSession {
    var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    var doneSets: Int { exercises.reduce(0) { $0 + $1.doneCount } }
    var isAllDone: Bool { totalSets > 0 && doneSets == totalSets }
    var isFinished: Bool { finishedAt != nil }

    /// Duration of a finished session, or time elapsed until `now` for a running one.
    func duration(now: Date) -> TimeInterval {
        max(0, (finishedAt ?? now).timeIntervalSince(startedAt))
    }

    /// Index of the exercise the user is on: the cursor exercise while it still has undone sets,
    /// otherwise the first exercise with undone sets. `nil` when everything is done.
    var currentExerciseIndex: Int? {
        if let id = cursorExerciseID,
           let index = exercises.firstIndex(where: { $0.id == id }),
           exercises[index].hasUndoneSets {
            return index
        }
        return exercises.firstIndex(where: \.hasUndoneSets)
    }

    /// The set the bottom panel shows: first undone set of the current exercise.
    var currentPosition: SetPosition? {
        guard let e = currentExerciseIndex else { return nil }
        let sets = exercises[e].sets
        let selected = sets.firstIndex { $0.id == selectedSetID && !$0.isDone }
        guard let s = selected ?? sets.firstIndex(where: { !$0.isDone }) else { return nil }
        return SetPosition(exerciseIndex: e, setIndex: s)
    }

    var currentExercise: SessionExercise? {
        currentExerciseIndex.map { exercises[$0] }
    }

    var currentSet: SessionSet? {
        currentPosition.map { exercises[$0.exerciseIndex].sets[$0.setIndex] }
    }

    /// The most recently completed set (what "back" will undo).
    var lastCompletedPosition: SetPosition? {
        var best: (order: Int, position: SetPosition)?
        for (e, exercise) in exercises.enumerated() {
            for (s, set) in exercise.sets.enumerated() {
                guard let order = set.doneOrder else { continue }
                if best == nil || order > best!.order {
                    best = (order, SetPosition(exerciseIndex: e, setIndex: s))
                }
            }
        }
        return best?.position
    }

    var canUndo: Bool { lastCompletedPosition != nil }

    /// End of the current rest. `nil` when the timer is off, was skipped, or there is nothing left to do.
    func restEnd(seconds: Int) -> Date? {
        guard seconds > 0, currentSet != nil, let last = lastCompletionDate,
              last > (restSkippedThrough ?? .distantPast) else { return nil }
        return last.addingTimeInterval(Double(seconds))
    }

    /// Time of the latest completed set.
    var lastCompletionDate: Date? {
        exercises.flatMap(\.sets).compactMap(\.completedAt).max()
    }

    /// A pause this long after the last set means the workout was simply not closed in time.
    static let forgottenAfter: TimeInterval = 3600

    /// `true` when the user obviously left without tapping "Закончить".
    func isForgotten(at date: Date) -> Bool {
        guard let last = lastCompletionDate else { return false }
        return date.timeIntervalSince(last) > Self.forgottenAfter
    }

    /// When a workout finished at `date` really ended. A forgotten one ended with its last set: otherwise it would
    /// be recorded (and exported to Apple Health) as a 20-hour workout on the wrong day.
    func endDate(finishingAt date: Date) -> Date {
        let end = isForgotten(at: date) ? (lastCompletionDate ?? date) : date
        return max(startedAt, end)
    }

    /// What has to be remembered for next time after this workout: the sets per exercise that was performed.
    /// `plan` returns the sets remembered so far.
    ///
    /// - The full list of sets of an exercise becomes its plan. If it was added once more as an extra round,
    ///   the first card counts, not the finisher.
    /// - An exercise swapped for an analog mid-way (and that analog) only did a part of the sets. Their number says
    ///   nothing, so the old one stays, but the weights and reps that were really lifted are remembered.
    func rememberedSets(plan: (String) -> [SetSpec]) -> [String: [SetSpec]] {
        var result: [String: [SetSpec]] = [:]
        for (id, cards) in Dictionary(grouping: exercises.filter(\.isStarted), by: \.exerciseID) {
            if let full = cards.first(where: \.updatesPlan) {
                result[id] = full.sets.map(\.spec)
            } else {
                result[id] = Self.merge(done: cards.flatMap(\.doneSets).map(\.spec), into: plan(id))
            }
        }
        return result
    }

    /// Writes the performed sets over the beginning of `plan`. The sets that were not reached follow the last
    /// performed one if they had the same value before, like in the set editors.
    private static func merge(done: [SetSpec], into plan: [SetSpec]) -> [SetSpec] {
        guard let last = done.last else { return plan }
        guard !plan.isEmpty else { return Array(done.prefix(Limits.maxSetsPerExercise)) }
        guard done.count < plan.count else { return Array(done.prefix(plan.count)) }
        let replaced = plan[done.count - 1]
        return done + plan.dropFirst(done.count).map { old in
            SetSpec(
                weight: old.weight == replaced.weight ? last.weight : old.weight,
                reps: old.reps == replaced.reps ? last.reps : old.reps
            )
        }
    }

    func exercise(_ id: UUID) -> SessionExercise? {
        exercises.first { $0.id == id }
    }

    func progress(ofExerciseAt index: Int) -> ExerciseProgress {
        guard exercises.indices.contains(index) else { return .upcoming }
        if index == currentExerciseIndex { return .current }
        return exercises[index].isCompleted ? .done : .upcoming
    }

    func progress(of exerciseID: UUID) -> ExerciseProgress {
        guard let index = exercises.firstIndex(where: { $0.id == exerciseID }) else { return .upcoming }
        return progress(ofExerciseAt: index)
    }
}

// MARK: - Mutations (pure, unit-tested)

extension WorkoutSession {
    /// ">" — marks the current set as done and moves on.
    @discardableResult
    mutating func completeCurrentSet(at date: Date) -> Bool {
        guard let position = currentPosition else { return false }
        let e = position.exerciseIndex
        exercises[e].sets[position.setIndex].completedAt = date
        exercises[e].sets[position.setIndex].doneOrder = completionCounter
        selectedSetID = nil
        completionCounter += 1
        cursorExerciseID = exercises[e].hasUndoneSets ? exercises[e].id : nextUndoneExerciseID(after: e)
        return true
    }

    /// "<" — the previously completed set becomes not done again and is current.
    @discardableResult
    mutating func undoLastSet() -> Bool {
        guard let position = lastCompletedPosition else { return false }
        selectedSetID = nil
        exercises[position.exerciseIndex].sets[position.setIndex].completedAt = nil
        exercises[position.exerciseIndex].sets[position.setIndex].doneOrder = nil
        cursorExerciseID = exercises[position.exerciseIndex].id
        return true
    }

    /// Changes weight and/or reps of a set. When an *undone* set is edited, the following undone sets of
    /// the same exercise that had the same old value follow the change (straight sets stay straight).
    mutating func updateSet(exerciseID: UUID, setID: UUID, weight: Double? = nil, reps: Int? = nil, propagate: Bool = true) {
        guard let e = exercises.firstIndex(where: { $0.id == exerciseID }),
              let s = exercises[e].sets.firstIndex(where: { $0.id == setID }) else { return }
        let old = exercises[e].sets[s]
        let newWeight = weight.map(Limits.clampWeight)
        let newReps = reps.map(Limits.clampReps)
        if let newWeight { exercises[e].sets[s].weight = newWeight }
        if let newReps { exercises[e].sets[s].reps = newReps }
        guard propagate, !old.isDone else { return }
        for i in exercises[e].sets.indices where i > s && !exercises[e].sets[i].isDone {
            if let newWeight, exercises[e].sets[i].weight == old.weight {
                exercises[e].sets[i].weight = newWeight
            }
            if let newReps, exercises[e].sets[i].reps == old.reps {
                exercises[e].sets[i].reps = newReps
            }
        }
    }

    /// Appends one more set (a copy of the last one) to the exercise.
    @discardableResult
    mutating func addSet(toExercise exerciseID: UUID) -> Bool {
        guard let e = exercises.firstIndex(where: { $0.id == exerciseID }),
              exercises[e].sets.count < Limits.maxSetsPerExercise else { return false }
        // The user stays on the exercise he is doing; the reopened exercise becomes current only when nothing was left.
        let currentID = currentExercise?.id
        let template = exercises[e].sets.last?.spec ?? .fallback
        exercises[e].sets.append(SessionSet(template))
        cursorExerciseID = currentID ?? exercises[e].id
        return true
    }

    /// Removes a set. The last remaining set of an exercise cannot be removed.
    @discardableResult
    mutating func removeSet(_ setID: UUID, fromExercise exerciseID: UUID) -> Bool {
        guard let e = exercises.firstIndex(where: { $0.id == exerciseID }),
              exercises[e].sets.count > 1,
              let s = exercises[e].sets.firstIndex(where: { $0.id == setID }) else { return false }
        let currentID = currentExercise?.id
        exercises[e].sets.remove(at: s)
        settleCursor(on: currentID)
        return true
    }

    /// Replaces an exercise with an analog.
    /// - Not started: replaced in place with `plannedSets` (a half left by an earlier split keeps its number of sets).
    /// - Partly done: the done sets stay with the original exercise and the remaining ones move to the analog.
    @discardableResult
    mutating func swapExercise(_ id: UUID, to newExerciseID: String, plannedSets: [SetSpec]) -> Bool {
        guard let e = exercises.firstIndex(where: { $0.id == id }) else { return false }
        let old = exercises[e]
        guard old.exerciseID != newExerciseID else { return false }
        let remaining = old.sets.filter { !$0.isDone }
        guard !remaining.isEmpty else { return false }
        let currentID = currentExercise?.id

        if !old.isStarted {
            let specs: [SetSpec]
            if plannedSets.isEmpty {
                specs = old.sets.map { SetSpec(weight: 0, reps: $0.reps) }
            } else if old.updatesPlan {
                specs = plannedSets
            } else {
                // A half of an exercise split by an earlier swap stands for "the sets that were left":
                // their number stays, only the values come from the new exercise.
                specs = old.sets.indices.map { plannedSets[min($0, plannedSets.count - 1)] }
            }
            // Swapping back to the exercise this one stood in for: it is not a replacement of itself.
            let original = old.replacedExerciseID ?? old.exerciseID
            exercises[e].replacedExerciseID = original == newExerciseID ? nil : original
            exercises[e].exerciseID = newExerciseID
            exercises[e].sets = specs.map(SessionSet.init)
            cursorExerciseID = currentID
            return true
        }

        // Split: keep what was done under the original exercise.
        exercises[e].sets = old.doneSets
        exercises[e].updatesPlan = false
        var specs: [SetSpec] = []
        for i in remaining.indices {
            if plannedSets.isEmpty {
                specs.append(SetSpec(weight: 0, reps: remaining[i].reps))
            } else {
                specs.append(plannedSets[min(i, plannedSets.count - 1)])
            }
        }
        let replacement = SessionExercise(
            exerciseID: newExerciseID,
            sets: specs.map(SessionSet.init),
            updatesPlan: false,
            replacedExerciseID: old.exerciseID
        )
        exercises.insert(replacement, at: e + 1)
        cursorExerciseID = currentID == old.id ? replacement.id : currentID
        return true
    }

    /// "Делать сейчас" — jump to another exercise that still has undone sets.
    @discardableResult
    mutating func makeCurrent(_ id: UUID) -> Bool {
        guard let exercise = exercises.first(where: { $0.id == id }), exercise.hasUndoneSets else { return false }
        selectedSetID = nil
        cursorExerciseID = id
        return true
    }

    mutating func appendExercise(exerciseID: String, sets: [SetSpec]) {
        let specs = sets.isEmpty ? [SetSpec.fallback] : sets
        let exercise = SessionExercise(exerciseID: exerciseID, sets: specs.map(SessionSet.init))
        let currentID = currentExercise?.id
        exercises.append(exercise)
        cursorExerciseID = currentID ?? exercise.id
    }

    @discardableResult
    mutating func removeExercise(_ id: UUID) -> Bool {
        guard let e = exercises.firstIndex(where: { $0.id == id }) else { return false }
        let currentID = currentExercise?.id
        exercises.remove(at: e)
        if currentID == id {
            // Continue with whatever now sits at the removed position (or wrap around).
            cursorExerciseID = nextUndoneExerciseID(after: e - 1)
        } else {
            cursorExerciseID = currentID
        }
        return true
    }

    // MARK: Helpers

    /// First exercise with undone sets after `index`, wrapping around. `nil` when all is done.
    private func nextUndoneExerciseID(after index: Int) -> UUID? {
        let count = exercises.count
        guard count > 0 else { return nil }
        for offset in 1...count {
            let i = ((index + offset) % count + count) % count
            if exercises[i].hasUndoneSets { return exercises[i].id }
        }
        return nil
    }

    /// Re-anchors the saved cursor after sets were removed: stay on the exercise that was current while it
    /// still has undone sets, otherwise move on from it. `currentID` is the current exercise before the change.
    private mutating func settleCursor(on currentID: UUID?) {
        guard let currentID, let index = exercises.firstIndex(where: { $0.id == currentID }) else {
            cursorExerciseID = exercises.first(where: \.hasUndoneSets)?.id
            return
        }
        cursorExerciseID = exercises[index].hasUndoneSets ? currentID : nextUndoneExerciseID(after: index)
    }
}
