import Foundation
import Observation

/// Single source of truth of the app. Every mutation is persisted immediately; all data stays on the device.
///
/// Key rule (the reason the app exists): the plan of an exercise — its sets, weight and reps — is remembered
/// per exercise *type*. Whenever the same exercise shows up again (in any workout, on any day) it comes with the
/// weight and number of sets it had last time.
@Observable
final class AppStore {
    private(set) var profile: UserProfile?
    private(set) var customExercises: [ExerciseDef] = []
    /// Remembered sets per exercise id.
    private(set) var plans: [String: [PlanSet]] = [:]
    /// How exercises are recorded, where the user changed the default.
    private(set) var exerciseOptions: [String: ExerciseOptions] = [:]
    private(set) var workouts: [Workout] = []
    var watchPulse: (sessionID: UUID, bpm: Int, date: Date)?
    private(set) var activeSession: WorkoutSession?
    /// Finished sessions, newest first.
    private(set) var history: [WorkoutSession] = []

    /// Called after a session was finished and saved (used to export the workout to Apple Health).
    @ObservationIgnored var onSessionFinished: ((WorkoutSession) -> Void)?

    @ObservationIgnored var onChange: (() -> Void)?
    private(set) var watchReceipts: [UUID: Int] = [:]
    /// Receipts that are on disk. Only these are sent to the watch: it deletes what is confirmed.
    @ObservationIgnored private(set) var savedReceipts: [UUID: Int] = [:]
    @ObservationIgnored private let persistence: Persistence
    @ObservationIgnored private let now: () -> Date

    /// Plan used for an exercise that was never performed or edited: 3 × 10, weight not set yet.
    static let defaultPlanSpecs = SetSpec.defaultPlan

    private static let fallbackPlan: [PlanSet] = [
        PlanSet(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!, weight: 0, reps: 10),
        PlanSet(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!, weight: 0, reps: 10),
        PlanSet(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A3")!, weight: 0, reps: 10),
    ]

    init(persistence: Persistence, now: @escaping () -> Date = { Date() }) {
        self.persistence = persistence
        self.now = now
        let state = persistence.loadState() ?? PersistedState()
        watchReceipts = state.watchReceipts
        savedReceipts = state.watchReceipts
        profile = state.profile
        customExercises = state.customExercises
        plans = state.plans
        exerciseOptions = state.exerciseOptions
        workouts = state.workouts
        activeSession = state.activeSession
        history = persistence.loadHistory()
            .filter(\.isFinished)
            .sorted { $0.startedAt > $1.startedAt }
        repairAfterLoad()
    }

    // MARK: - Persistence

    /// The last write did not reach the disk (most likely the iPhone is full). Everything is still in memory.
    var saveFailed: Bool { failedSaves > 0 }
    /// Failed writes in a row.
    private(set) var failedSaves = 0
    @ObservationIgnored private var isHistoryUnsaved = false

    /// Writes everything again after a failed save.
    func retrySaving() {
        guard saveFailed else { return }
        saveState()
    }

    private func saveState() {
        defer { onChange?() }
        // A finished workout leaves the saved state only when the saved history has it. Until then the disk keeps
        // it as running, so it cannot get lost even if the app is closed.
        if isHistoryUnsaved, !saveHistory() { return }
        var state = PersistedState(
            profile: profile,
            customExercises: customExercises,
            plans: plans,
            workouts: workouts,
            activeSession: activeSession
        )
        state.watchReceipts = watchReceipts
        state.exerciseOptions = exerciseOptions
        let success = persistence.saveState(state)
        if success { savedReceipts = watchReceipts }
        reportSave(success)
    }

    private func reportSave(_ success: Bool) {
        if !success {
            failedSaves += 1
        } else if failedSaves > 0 {
            failedSaves = 0
        }
    }

    func receive(_ queue: WatchQueue) {
        // Nothing may be confirmed before there is a profile to record it for: the watch deletes what is confirmed.
        guard isOnboarded, let first = queue.pending.first else { return }
        for command in queue.pending {
            // The watch sends everything that was not confirmed. If it starts later than expected, the phone has
            // lost receipts: go on from there, otherwise nothing from this watch would ever be accepted again.
            guard command.sequence == max(watchReceipts[queue.source] ?? 0, first.sequence - 1) + 1 else { continue }
            // Two independent offline starts must not overwrite each other.
            // The watch retries its queued session once the phone workout ends.
            if case .start = command.action, let current = activeSession, current.id != command.sessionID { return }
            watchReceipts[queue.source] = command.sequence
            if case let .restDuration(id, seconds) = command.action {
                setRest(seconds, for: id)
                continue
            }
            if case .start(let session) = command.action, activeSession == nil,
               session.id == command.sessionID, !session.isFinished, session.totalSets > 0,
               historySession(session.id) == nil {
                activeSession = session
            }
            if var current = activeSession, current.id == command.sessionID {
                if case .finish(let date) = command.action {
                    _ = finishSession(at: date)
                    continue
                }
                command.action.apply(to: &current)
                activeSession = current
            }
            saveState()
        }
    }

    @discardableResult
    private func saveHistory() -> Bool {
        isHistoryUnsaved = !persistence.saveHistory(history)
        if isHistoryUnsaved { reportSave(false) }
        return !isHistoryUnsaved
    }

    private func repairAfterLoad() {
        var changed = false
        // A crash between the two writes of `finishSession` can leave the finished session marked active:
        // the history already has it, the state (plans, dates) was not written. Finish the job, so the
        // workout is not offered a second time and its weights are still remembered.
        if let session = activeSession, let recorded = history.first(where: { $0.id == session.id }) {
            rememberProgress(of: recorded)
            activeSession = nil
            changed = true
        } else if let session = activeSession, session.isFinished {
            activeSession = nil
            changed = true
        }
        // A session without exercises cannot be continued.
        if let session = activeSession, session.exercises.isEmpty {
            activeSession = nil
            changed = true
        }
        for workout in workouts {
            for entry in workout.entries where (plans[entry.exerciseID] ?? []).isEmpty {
                plans[entry.exerciseID] = Self.defaultPlanSpecs.map(PlanSet.init)
                changed = true
            }
        }
        if changed { saveState() }
    }

    // MARK: - Profile

    var isOnboarded: Bool { profile != nil }

    func completeOnboarding(_ newProfile: UserProfile) {
        profile = newProfile
        saveState()
    }

    func updateProfile(_ mutate: (inout UserProfile) -> Void) {
        guard var updated = profile else { return }
        mutate(&updated)
        guard updated != profile else { return }
        profile = updated
        saveState()
    }

    // MARK: - Exercises

    /// Built-in catalog plus the user's own exercises (without archived ones).
    var allExercises: [ExerciseDef] {
        ExerciseCatalog.builtIn + customExercises.filter { !$0.isArchived }
    }

    func exercise(_ id: String) -> ExerciseDef {
        if let builtIn = ExerciseCatalog.byID[id] { return builtIn }
        return customExercises.first { $0.id == id } ?? .unknown(id)
    }

    func isBodyweight(_ exerciseID: String) -> Bool {
        exercise(exerciseID).isBodyweight
    }

    /// Creates a user exercise. Returns the existing exercise when one with the same name already exists.
    @discardableResult
    func createCustomExercise(name: String, muscle: MuscleGroup, equipment: Equipment) -> ExerciseDef? {
        let trimmed = Self.cleanName(name)
        guard !trimmed.isEmpty else { return nil }
        if let existing = allExercises.first(where: { $0.name.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            return existing
        }
        if let index = customExercises.firstIndex(where: { $0.isArchived && $0.name.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            customExercises[index].isArchived = false
            customExercises[index].muscle = muscle
            customExercises[index].equipment = equipment
            saveState()
            return customExercises[index]
        }
        let exercise = ExerciseDef(
            id: "custom-\(UUID().uuidString.lowercased())",
            name: trimmed,
            muscle: muscle,
            equipment: equipment,
            pattern: "",
            hint: [],
            isCustom: true
        )
        customExercises.append(exercise)
        saveState()
        return exercise
    }

    /// Edits a user exercise. `hint` lines are the user's own technique notes.
    func updateCustomExercise(_ id: String, name: String? = nil, muscle: MuscleGroup? = nil, equipment: Equipment? = nil, hint: [String]? = nil) {
        guard let index = customExercises.firstIndex(where: { $0.id == id }) else { return }
        if let name {
            let trimmed = Self.cleanName(name)
            if !trimmed.isEmpty { customExercises[index].name = trimmed }
        }
        if let muscle { customExercises[index].muscle = muscle }
        if let equipment { customExercises[index].equipment = equipment }
        if let hint {
            customExercises[index].hint = hint
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        saveState()
    }

    /// Hides a user exercise from the picker and removes it from workout templates. History keeps it.
    func archiveCustomExercise(_ id: String) {
        guard let index = customExercises.firstIndex(where: { $0.id == id }) else { return }
        customExercises[index].isArchived = true
        for w in workouts.indices {
            workouts[w].entries.removeAll { $0.exerciseID == id }
        }
        saveState()
    }

    /// A short list of what to do instead of `id`.
    func replacements(for id: String, excluding excluded: Set<String> = []) -> Replacements {
        Replacements.find(
            for: exercise(id), among: allExercises, excluded: excluded, performed: Set(performedExerciseIDs())
        )
    }

    // MARK: - How exercises are recorded

    func options(for exerciseID: String) -> ExerciseOptions {
        exerciseOptions[exerciseID] ?? ExerciseCatalog.defaultOptions(for: exerciseID)
    }

    func style(for exerciseID: String) -> ExerciseStyle {
        exercise(exerciseID).style(options(for: exerciseID))
    }

    /// Style of an exercise as it was recorded in a workout.
    func style(of card: SessionExercise) -> ExerciseStyle {
        exercise(card.exerciseID).style(card.options)
    }

    /// "На каждую ногу". It is a property of the exercise, so the running workout changes too.
    func setPerSide(_ perSide: Bool, for exerciseID: String) {
        changeOptions(of: exerciseID) { $0.perSide = perSide }
    }

    /// "Комплекс": no weights and sets. The remembered sets are kept for the way back.
    func setComplex(_ isComplex: Bool, for exerciseID: String) {
        changeOptions(of: exerciseID) { $0.isComplex = isComplex }
    }

    private func changeOptions(of exerciseID: String, _ change: (inout ExerciseOptions) -> Void) {
        let old = options(for: exerciseID)
        var new = old
        change(&new)
        // Each card has options of its own: it may have been started before the remembered ones changed.
        var session = activeSession
        for index in session?.exercises.indices ?? 0..<0 {
            guard var card = session?.exercises[index], card.exerciseID == exerciseID else { continue }
            var options = card.options
            change(&options)
            if options.isComplex == card.options.isComplex {
                card.options = options
            } else if !card.isStarted {
                card.switchMode(planSpecs(for: exerciseID), options)
            }
            session?.exercises[index] = card
        }
        guard new != old || session != activeSession else { return }
        if new != old { exerciseOptions[exerciseID] = new }
        activeSession = session
        saveState()
    }

    /// Exercises the user performed, most recent first, without duplicates.
    func recentExerciseIDs(limit: Int = 8) -> [String] {
        guard limit > 0 else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        for session in history {
            for exercise in session.exercises where exercise.isStarted {
                if seen.insert(exercise.exerciseID).inserted {
                    result.append(exercise.exerciseID)
                    if result.count >= limit { return result }
                }
            }
        }
        return result
    }

    private static func cleanName(_ name: String) -> String {
        let collapsed = name
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        // The cut may land right after a word: no dangling space at the end.
        return String(collapsed.prefix(Limits.maxNameLength)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Plans

    /// Remembered sets of an exercise (never empty).
    func plan(for exerciseID: String) -> [PlanSet] {
        if let plan = plans[exerciseID], !plan.isEmpty { return plan }
        return Self.fallbackPlan
    }

    func planSpecs(for exerciseID: String) -> [SetSpec] {
        plan(for: exerciseID).map(\.spec)
    }

    /// `true` when the exercise has remembered values (it was performed or edited before).
    func hasPlan(for exerciseID: String) -> Bool {
        !(plans[exerciseID] ?? []).isEmpty
    }

    private func ensurePlan(for exerciseID: String) {
        if (plans[exerciseID] ?? []).isEmpty {
            plans[exerciseID] = Self.defaultPlanSpecs.map(PlanSet.init)
        }
    }

    /// Edits a planned set. Following sets that had the same old value follow the change.
    /// A typed number of reps is a goal again, so it switches "до отказа" off.
    ///
    /// The three plan editors work on a copy of `plan(for:)`: an exercise that never had a plan gets one
    /// (with the ids the editor already shows) only when the edit really changes something, so the memory
    /// and the saved state never drift apart.
    func updatePlanSet(exerciseID: String, setID: UUID, weight: Double? = nil, reps: Int? = nil, toFailure: Bool? = nil) {
        let current = plan(for: exerciseID)
        var sets = current
        guard let index = sets.firstIndex(where: { $0.id == setID }) else { return }
        let old = current[index].spec
        let newWeight = weight.map(Limits.clampWeight)
        for i in sets.indices where i >= index {
            let spec = current[i].spec
            if let newWeight, spec.weight == old.weight { sets[i].weight = newWeight }
            guard spec.reps == old.reps, spec.toFailure == old.toFailure else { continue }
            if let toFailure { sets[i].setToFailure(toFailure) }
            if let reps {
                sets[i].reps = Limits.clampReps(reps)
                sets[i].toFailure = false
            }
        }
        guard sets != current else { return }
        plans[exerciseID] = sets
        saveState()
    }

    /// "До отказа" for every planned set.
    func setPlanToFailure(_ toFailure: Bool, exerciseID: String) {
        let current = plan(for: exerciseID)
        var sets = current
        for index in sets.indices { sets[index].setToFailure(toFailure) }
        guard sets != current else { return }
        plans[exerciseID] = sets
        saveState()
    }

    /// Adds a set (a copy of the last one) to the plan.
    func addPlanSet(exerciseID: String) {
        var sets = plan(for: exerciseID)
        guard sets.count < Limits.maxSetsPerExercise else { return }
        let last = sets.last
        sets.append(PlanSet(weight: last?.weight ?? 0, reps: last?.reps ?? SetSpec.fallback.reps, toFailure: last?.toFailure ?? false))
        plans[exerciseID] = sets
        saveState()
    }

    /// Removes a planned set. The last remaining set cannot be removed.
    func removePlanSet(exerciseID: String, setID: UUID) {
        var sets = plan(for: exerciseID)
        guard sets.count > 1, let index = sets.firstIndex(where: { $0.id == setID }) else { return }
        sets.remove(at: index)
        plans[exerciseID] = sets
        saveState()
    }

    // MARK: - Workouts

    func workout(_ id: UUID) -> Workout? {
        workouts.first { $0.id == id }
    }

    /// "Тренировка 3" — first free default name.
    func defaultWorkoutName() -> String {
        let names = Set(workouts.map { $0.name.lowercased() })
        var number = workouts.count + 1
        while names.contains("тренировка \(number)") { number += 1 }
        return "Тренировка \(number)"
    }

    @discardableResult
    func createWorkout(name: String, exerciseIDs: [String] = []) -> Workout {
        let trimmed = Self.cleanName(name)
        var seen = Set<String>()
        let unique = exerciseIDs.filter { seen.insert($0).inserted }
        unique.forEach(ensurePlan)
        let workout = Workout(
            name: trimmed.isEmpty ? defaultWorkoutName() : trimmed,
            entries: unique.map { WorkoutEntry(exerciseID: $0) },
            createdAt: now()
        )
        workouts.append(workout)
        saveState()
        return workout
    }

    func setRest(_ seconds: Int, for id: UUID) {
        guard let index = workouts.firstIndex(where: { $0.id == id }) else { return }
        workouts[index].restSeconds = min(600, max(0, seconds))
        if activeSession?.workoutID == id { activeSession?.restSeconds = workouts[index].restSeconds }
        saveState()
    }

    func renameWorkout(_ id: UUID, to name: String) {
        let trimmed = Self.cleanName(name)
        guard !trimmed.isEmpty, let index = workouts.firstIndex(where: { $0.id == id }) else { return }
        workouts[index].name = trimmed
        saveState()
    }

    func deleteWorkout(_ id: UUID) {
        workouts.removeAll { $0.id == id }
        saveState()
    }

    @discardableResult
    func duplicateWorkout(_ id: UUID) -> Workout? {
        guard let index = workouts.firstIndex(where: { $0.id == id }) else { return nil }
        let source = workouts[index]
        // A long name is shortened so the mark always fits: the copy must be distinguishable from the source.
        let mark = " (копия)"
        let base = String(source.name.prefix(Limits.maxNameLength - mark.count)).trimmingCharacters(in: .whitespaces)
        var copy = Workout(
            name: base + mark,
            entries: source.entries.map { WorkoutEntry(exerciseID: $0.exerciseID) },
            createdAt: now()
        )
        copy.restSeconds = source.restSeconds
        workouts.insert(copy, at: index + 1)
        saveState()
        return copy
    }

    func moveWorkouts(fromOffsets source: IndexSet, toOffset destination: Int) {
        workouts.moveItems(fromOffsets: source, toOffset: destination)
        saveState()
    }

    /// Adds exercises to a workout (already present ones are skipped). Each comes with its remembered plan.
    func addExercises(_ exerciseIDs: [String], toWorkout id: UUID) {
        guard let index = workouts.firstIndex(where: { $0.id == id }) else { return }
        var present = Set(workouts[index].exerciseIDs)
        for exerciseID in exerciseIDs where present.insert(exerciseID).inserted {
            ensurePlan(for: exerciseID)
            workouts[index].entries.append(WorkoutEntry(exerciseID: exerciseID))
        }
        saveState()
    }

    func removeEntry(_ entryID: UUID, fromWorkout id: UUID) {
        guard let index = workouts.firstIndex(where: { $0.id == id }) else { return }
        workouts[index].entries.removeAll { $0.id == entryID }
        saveState()
    }

    func removeEntries(atOffsets offsets: IndexSet, fromWorkout id: UUID) {
        guard let index = workouts.firstIndex(where: { $0.id == id }) else { return }
        for offset in offsets.sorted(by: >) where workouts[index].entries.indices.contains(offset) {
            workouts[index].entries.remove(at: offset)
        }
        saveState()
    }

    /// Drag-and-drop reordering of exercises in a workout.
    func moveEntries(inWorkout id: UUID, fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let index = workouts.firstIndex(where: { $0.id == id }) else { return }
        workouts[index].entries.moveItems(fromOffsets: source, toOffset: destination)
        saveState()
    }

    /// Permanently replaces an exercise in a workout template with another one.
    func replaceEntry(_ entryID: UUID, inWorkout id: UUID, with exerciseID: String) {
        guard let index = workouts.firstIndex(where: { $0.id == id }),
              let entryIndex = workouts[index].entries.firstIndex(where: { $0.id == entryID }) else { return }
        if workouts[index].entries.contains(where: { $0.exerciseID == exerciseID && $0.id != entryID }) {
            // Already in the workout: just drop the replaced entry to avoid duplicates.
            workouts[index].entries.remove(at: entryIndex)
        } else {
            ensurePlan(for: exerciseID)
            workouts[index].entries[entryIndex].exerciseID = exerciseID
        }
        saveState()
    }

    // MARK: - Active session

    /// Starts a workout from a template. Fails when another session is running or the workout is empty.
    @discardableResult
    func startSession(workoutID: UUID) -> Bool {
        guard activeSession == nil, let workout = workout(workoutID), !workout.entries.isEmpty else { return false }
        let exercises = workout.entries.map { entry in
            SessionExercise.planned(entry.exerciseID, planSpecs(for: entry.exerciseID), options(for: entry.exerciseID))
        }
        activeSession = WorkoutSession(workoutID: workout.id, title: workout.name, startedAt: now(), exercises: exercises)
        activeSession?.restSeconds = workout.restDuration
        saveState()
        return true
    }

    private func mutateSession(_ body: (inout WorkoutSession) -> Void) {
        guard var session = activeSession else { return }
        body(&session)
        guard session != activeSession else { return }
        activeSession = session
        saveState()
    }

    /// ">" on the active workout panel.
    func completeCurrentSet() {
        let date = now()
        mutateSession { $0.completeCurrentSet(at: date) }
    }

    /// When the current rest of `session` ends.
    func restEnd(of session: WorkoutSession) -> Date? {
        session.restEnd(seconds: session.restSeconds ?? session.workoutID.flatMap(workout)?.restDuration ?? 120)
    }

    func skipRest() {
        mutateSession { $0.restSkippedThrough = $0.lastCompletionDate }
    }

    /// "<" on the active workout panel.
    func undoLastSet() {
        mutateSession { $0.undoLastSet() }
    }

    func updateSessionSet(exerciseID: UUID, setID: UUID, weight: Double? = nil, reps: Int? = nil, toFailure: Bool? = nil) {
        mutateSession { $0.updateSet(exerciseID: exerciseID, setID: setID, weight: weight, reps: reps, toFailure: toFailure) }
    }

    /// "До отказа" for every set that is still to be done, or for all when there is none left.
    func setSessionToFailure(_ toFailure: Bool, exerciseID: UUID) {
        mutateSession { session in
            let sets = session.exercise(exerciseID)?.sets ?? []
            let open = sets.filter { !$0.isDone }
            // With everything done it is a note about what was done.
            for set in open.isEmpty ? sets : open {
                session.updateSet(exerciseID: exerciseID, setID: set.id, toFailure: toFailure, propagate: false)
            }
        }
    }

    func addSessionSet(exerciseID: UUID) {
        mutateSession { $0.addSet(toExercise: exerciseID) }
    }

    func removeSessionSet(exerciseID: UUID, setID: UUID) {
        mutateSession { $0.removeSet(setID, fromExercise: exerciseID) }
    }

    /// Swaps a session exercise for an analog. The analog comes with its own remembered sets;
    /// when it was never done before it inherits the set count and reps of the replaced exercise.
    func swapSessionExercise(_ id: UUID, to exerciseID: String) {
        var planned = hasPlan(for: exerciseID) ? planSpecs(for: exerciseID) : []
        let isTimed = exercise(exerciseID).isTimed
        if planned.isEmpty, let old = activeSession?.exercise(id), !old.options.isComplex,
           exercise(old.exerciseID).isTimed != isTimed {
            // Seconds of a plank say nothing about repetitions, and the other way round.
            planned = old.sets.filter { !$0.isDone }.map {
                SetSpec(weight: 0, reps: isTimed ? 30 : SetSpec.fallback.reps, toFailure: $0.toFailure).goal
            }
        }
        let options = options(for: exerciseID)
        mutateSession { $0.swapExercise(id, to: exerciseID, plannedSets: planned, options: options) }
    }

    /// "Делать сейчас": makes another unfinished exercise the current one.
    func makeCurrent(_ id: UUID) {
        mutateSession { $0.makeCurrent(id) }
    }

    /// Adds exercises to the running session only (the template is not changed).
    func addSessionExercises(_ exerciseIDs: [String]) {
        mutateSession { session in
            var present = Set(session.exercises.filter(\.hasUndoneSets).map(\.exerciseID))
            for exerciseID in exerciseIDs where present.insert(exerciseID).inserted {
                // One more round of a finished exercise continues with today's weights, not with last week's.
                let today = session.rememberedSets(plan: planSpecs)[exerciseID]
                session.appendExercise(
                    exerciseID: exerciseID, sets: today ?? planSpecs(for: exerciseID), options: options(for: exerciseID)
                )
            }
        }
    }

    func removeSessionExercise(_ id: UUID) {
        mutateSession { $0.removeExercise(id) }
    }

    /// Finishes the workout and records the progress. Returns `nil` (and discards the session)
    /// when not a single set was completed.
    @discardableResult
    func finishSession() -> SessionSummary? { finishSession(at: now()) }

    private func finishSession(at date: Date) -> SessionSummary? {
        guard var session = activeSession else { return nil }
        guard session.doneSets > 0 else {
            discardSession()
            return nil
        }
        session.finishedAt = session.endDate(finishingAt: date)
        session.cursorExerciseID = nil

        rememberProgress(of: session)
        // Newest first. A workout done on the watch may arrive after a later one from the phone.
        let index = history.firstIndex { $0.startedAt <= session.startedAt } ?? history.endIndex
        history.insert(session, at: index)
        activeSession = nil
        saveHistory()
        saveState()
        onSessionFinished?(session)
        return summary(for: session)
    }

    /// Remembers weight, reps and number of sets of every performed exercise of a finished session for next
    /// time, and when its workout was last performed.
    private func rememberProgress(of session: WorkoutSession) {
        for (exerciseID, sets) in session.rememberedSets(plan: planSpecs) {
            let old = plans[exerciseID] ?? []
            plans[exerciseID] = sets.enumerated().map { index, spec in
                var set = PlanSet(spec)
                // The number behind "до отказа" stays, for the day it is switched off.
                if spec.toFailure, old.indices.contains(index) { set.reps = old[index].reps }
                return set
            }
        }
        if let workoutID = session.workoutID, let finishedAt = session.finishedAt,
           let index = workouts.firstIndex(where: { $0.id == workoutID }) {
            workouts[index].lastPerformedAt = max(workouts[index].lastPerformedAt ?? .distantPast, finishedAt)
        }
    }

    /// Cancels the running workout without recording anything.
    func discardSession() {
        guard activeSession != nil else { return }
        activeSession = nil
        saveState()
    }

    // MARK: - History and statistics

    func historySession(_ id: UUID) -> WorkoutSession? {
        history.first { $0.id == id }
    }

    func deleteHistorySession(_ id: UUID) {
        guard let index = history.firstIndex(where: { $0.id == id }) else { return }
        let removed = history.remove(at: index)
        if let workoutID = removed.workoutID, let w = workouts.firstIndex(where: { $0.id == workoutID }) {
            workouts[w].lastPerformedAt = history
                .filter { $0.workoutID == workoutID }
                .compactMap(\.finishedAt)
                .max()
        }
        saveHistory()
        saveState()
    }

    func stats(for exerciseID: String) -> ExerciseStats {
        StatsEngine.stats(for: exerciseID, in: history)
    }

    func summary(for session: WorkoutSession) -> SessionSummary {
        StatsEngine.summary(
            for: session,
            history: history,
            bodyWeightKg: profile?.weightKg,
            isBodyweight: { self.isBodyweight($0) },
            now: now()
        )
    }

    /// Exercises that have history, most recently performed first.
    func performedExerciseIDs() -> [String] {
        recentExerciseIDs(limit: .max)
    }

    // MARK: - Maintenance

    /// Erases everything, including the profile (the app returns to onboarding).
    func resetAllData() {
        profile = nil
        customExercises = []
        plans = [:]
        exerciseOptions = [:]
        workouts = []
        activeSession = nil
        history = []
        saveHistory()
        saveState()
    }

    #if DEBUG
    /// Development only: injects already finished sessions (demo data, tests).
    func debugInsertHistory(_ sessions: [WorkoutSession]) {
        history = (history + sessions.filter(\.isFinished)).sorted { $0.startedAt > $1.startedAt }
        for index in workouts.indices {
            let workoutID = workouts[index].id
            if let latest = history.filter({ $0.workoutID == workoutID }).compactMap(\.finishedAt).max() {
                workouts[index].lastPerformedAt = latest
            }
        }
        saveHistory()
        saveState()
    }
    #endif
}

// MARK: - Collection helpers

extension Array {
    /// Foundation-only equivalent of SwiftUI's `move(fromOffsets:toOffset:)`.
    mutating func moveItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        let valid = source.filter { indices.contains($0) }
        guard !valid.isEmpty else { return }
        let clamped = Swift.min(Swift.max(destination, 0), count)
        let moving = valid.map { self[$0] }
        let insertion = clamped - valid.filter { $0 < clamped }.count
        for index in valid.sorted(by: >) {
            remove(at: index)
        }
        insert(contentsOf: moving, at: insertion)
    }
}
