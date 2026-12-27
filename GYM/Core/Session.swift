import Foundation

// MARK: - Session models

struct SessionSet: Codable, Identifiable, Hashable {
    var id: UUID
    var weight: Double
    /// For a set to failure: how many were done, 0 while that is not known.
    var reps: Int
    var toFailure = false
    /// The planned number while the set is "до отказа", so switching that off brings it back.
    var goalReps: Int?
    /// Wall-clock time the set was completed.
    var completedAt: Date?
    /// Monotonic completion index inside the session. `nil` = not done. Drives "undo".
    var doneOrder: Int?
    /// Position in the remembered plan this set came from. `nil` for sets added during the workout.
    var planIndex: Int?

    /// Sets of an exercise as they are remembered.
    static func planned(_ specs: [SetSpec]) -> [SessionSet] {
        specs.enumerated().map { index, spec in
            var set = SessionSet(spec)
            set.planIndex = index
            return set
        }
    }

    init(id: UUID = UUID(), weight: Double, reps: Int, completedAt: Date? = nil, doneOrder: Int? = nil) {
        self.id = id
        self.weight = weight
        self.reps = reps
        self.completedAt = completedAt
        self.doneOrder = doneOrder
    }

    init(_ spec: SetSpec) {
        self.init(weight: spec.weight, reps: spec.reps)
        toFailure = spec.toFailure
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        weight = try c.decode(Double.self, forKey: .weight)
        reps = try c.decode(Int.self, forKey: .reps)
        toFailure = try c.decodeIfPresent(Bool.self, forKey: .toFailure) ?? false
        goalReps = try c.decodeIfPresent(Int.self, forKey: .goalReps)
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        doneOrder = try c.decodeIfPresent(Int.self, forKey: .doneOrder)
        planIndex = try c.decodeIfPresent(Int.self, forKey: .planIndex)
    }

    var isDone: Bool { doneOrder != nil }
    var spec: SetSpec { SetSpec(weight: weight, reps: reps, toFailure: toFailure) }

    /// Same goal for the reps: such neighbours are edited together.
    func hasSameReps(as other: SessionSet) -> Bool {
        reps == other.reps && toFailure == other.toFailure
    }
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
    /// How the exercise was recorded in this workout. Frozen here, so later changes do not rewrite the history.
    var options = ExerciseOptions()
    /// The sets behind a complex: switching back continues with them.
    var setsBeforeComplex: [SessionSet]?

    /// Card of an exercise as it is offered at the start.
    static func planned(_ exerciseID: String, _ specs: [SetSpec], _ options: ExerciseOptions) -> SessionExercise {
        var card = SessionExercise(exerciseID: exerciseID, sets: [])
        card.setUp(specs, options)
        return card
    }

    /// Fills the card with undone sets.
    mutating func setUp(_ specs: [SetSpec], _ options: ExerciseOptions) {
        let own = SessionSet.planned(specs.isEmpty ? [.fallback] : specs)
        self.options = options
        sets = options.isComplex ? [SessionSet(.complex)] : own
        setsBeforeComplex = options.isComplex ? own : nil
    }

    /// Switches a card on which nothing was done yet between sets and a complex. Today's changes are kept.
    mutating func switchMode(_ specs: [SetSpec], _ options: ExerciseOptions) {
        let kept = options.isComplex ? sets : setsBeforeComplex
        setUp(specs, options)
        guard let kept else { return }
        if options.isComplex { setsBeforeComplex = kept } else { sets = kept }
    }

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
        options = try c.decodeIfPresent(ExerciseOptions.self, forKey: .options) ?? ExerciseOptions()
        setsBeforeComplex = try c.decodeIfPresent([SessionSet].self, forKey: .setsBeforeComplex)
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
    /// - A complex has no sets: whatever was remembered before it became one stays.
    /// - An exercise swapped for an analog mid-way (and that analog) only did a part of the sets. Their number says
    ///   nothing, so the old one stays, but the weights and reps that were really lifted are remembered.
    func rememberedSets(plan: (String) -> [SetSpec]) -> [String: [SetSpec]] {
        var result: [String: [SetSpec]] = [:]
        for (id, cards) in Dictionary(grouping: exercises.filter { $0.isStarted && !$0.options.isComplex }, by: \.exerciseID) {
            if let full = cards.first(where: \.updatesPlan) {
                result[id] = full.sets.map(\.spec.goal)
            } else {
                result[id] = Self.merge(done: cards.flatMap(\.doneSets), into: plan(id))
            }
        }
        return result
    }

    /// Writes the performed sets into their places in `plan`. The sets after them that were not reached follow
    /// if they had the same value before, like in the set editors.
    private static func merge(done: [SessionSet], into plan: [SetSpec]) -> [SetSpec] {
        // A default plan remembers no number of sets: all that was done counts.
        let canGrow = plan.isEmpty || plan == SetSpec.defaultPlan
        var performed: [Int: SetSpec] = [:]
        for set in done {
            var index = set.planIndex ?? 0
            while performed[index] != nil { index += 1 }
            performed[index] = set.spec.goal
        }
        var result = plan
        for index in performed.keys.sorted() {
            guard let spec = performed[index] else { continue }
            if plan.indices.contains(index) {
                result[index] = spec
            } else if canGrow, result.count < Limits.maxSetsPerExercise {
                result.append(spec)
            }
        }
        var last: Int?
        for index in plan.indices {
            if performed[index] != nil {
                last = index
            } else if let last {
                if plan[index].weight == plan[last].weight { result[index].weight = result[last].weight }
                if plan[index].reps == plan[last].reps, plan[index].toFailure == plan[last].toFailure {
                    result[index].reps = result[last].reps
                    result[index].toFailure = result[last].toFailure
                }
            }
        }
        return result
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

    /// Changes weight, reps and/or "до отказа" of a set. When an *undone* set is edited, the following undone sets of
    /// the same exercise that had the same old value follow the change (straight sets stay straight).
    ///
    /// The reps of a set to failure are what came out of it, so they never follow to other sets.
    mutating func updateSet(
        exerciseID: UUID, setID: UUID, weight: Double? = nil, reps: Int? = nil, toFailure: Bool? = nil, propagate: Bool = true
    ) {
        guard let e = exercises.firstIndex(where: { $0.id == exerciseID }), !exercises[e].options.isComplex,
              let s = exercises[e].sets.firstIndex(where: { $0.id == setID }) else { return }
        let old = exercises[e].sets[s]
        let newWeight = weight.map(Limits.clampWeight)
        // Number to go on with when "до отказа" is switched off.
        let usual = exercises[e].sets.last { !$0.toFailure && $0.reps > 0 }?.reps ?? SetSpec.fallback.reps

        func changeReps(_ set: inout SessionSet) {
            if let toFailure, toFailure != set.toFailure {
                set.toFailure = toFailure
                if toFailure {
                    if !set.isDone { (set.goalReps, set.reps) = (set.reps, 0) }
                } else {
                    if set.reps < 1 { set.reps = set.goalReps ?? usual }
                    set.goalReps = nil
                }
            }
            if let reps {
                set.reps = set.toFailure ? min(max(reps, 0), Limits.maxReps) : Limits.clampReps(reps)
            }
        }

        if let newWeight { exercises[e].sets[s].weight = newWeight }
        changeReps(&exercises[e].sets[s])
        guard propagate, !old.isDone else { return }
        let isResult = reps != nil && exercises[e].sets[s].toFailure
        for i in exercises[e].sets.indices where i > s && !exercises[e].sets[i].isDone {
            if let newWeight, exercises[e].sets[i].weight == old.weight {
                exercises[e].sets[i].weight = newWeight
            }
            if !isResult, exercises[e].sets[i].hasSameReps(as: old) {
                changeReps(&exercises[e].sets[i])
            }
        }
    }

    /// Appends one more set (a copy of the last one) to the exercise.
    @discardableResult
    mutating func addSet(toExercise exerciseID: UUID) -> Bool {
        guard let e = exercises.firstIndex(where: { $0.id == exerciseID }),
              !exercises[e].options.isComplex,
              exercises[e].sets.count < Limits.maxSetsPerExercise else { return false }
        // The user stays on the exercise he is doing; the reopened exercise becomes current only when nothing was left.
        let currentID = currentExercise?.id
        let template = exercises[e].sets.last?.spec.goal ?? .fallback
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
    mutating func swapExercise(
        _ id: UUID, to newExerciseID: String, plannedSets: [SetSpec], options: ExerciseOptions = ExerciseOptions()
    ) -> Bool {
        guard let e = exercises.firstIndex(where: { $0.id == id }) else { return false }
        let old = exercises[e]
        guard old.exerciseID != newExerciseID else { return false }
        let remaining = old.sets.filter { !$0.isDone }
        guard !remaining.isEmpty else { return false }
        let currentID = currentExercise?.id
        // Without a plan of its own the new exercise takes over the sets and reps, the weight is still to be entered.
        let left = old.setsBeforeComplex ?? remaining
        let inherited = old.options.isComplex && (old.updatesPlan || old.setsBeforeComplex == nil)
            ? SetSpec.defaultPlan
            : left.map { SetSpec(weight: 0, reps: $0.reps, toFailure: $0.toFailure).goal }

        if !old.isStarted {
            let specs: [SetSpec]
            if plannedSets.isEmpty {
                specs = inherited
            } else if old.updatesPlan {
                specs = plannedSets
            } else {
                // A half of an exercise split by an earlier swap stands for "the sets that were left":
                // their number stays, only the values come from the new exercise.
                specs = left.indices.map { plannedSets[min($0, plannedSets.count - 1)] }
            }
            // Swapping back to the exercise this one stood in for: it is not a replacement of itself.
            let original = old.replacedExerciseID ?? old.exerciseID
            exercises[e].replacedExerciseID = original == newExerciseID ? nil : original
            exercises[e].exerciseID = newExerciseID
            exercises[e].setUp(specs, options)
            cursorExerciseID = currentID
            return true
        }

        // Split: keep what was done under the original exercise.
        exercises[e].sets = old.doneSets
        exercises[e].updatesPlan = false
        var replacement = SessionExercise(exerciseID: newExerciseID, sets: [], updatesPlan: false, replacedExerciseID: old.exerciseID)
        replacement.setUp(
            plannedSets.isEmpty ? inherited : remaining.indices.map { plannedSets[min($0, plannedSets.count - 1)] },
            options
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

    mutating func appendExercise(exerciseID: String, sets: [SetSpec], options: ExerciseOptions = ExerciseOptions()) {
        let exercise = SessionExercise.planned(exerciseID, sets, options)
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
