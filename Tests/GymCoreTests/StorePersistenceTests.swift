import XCTest
@testable import GymCore

/// Everything stays on the phone: what one store wrote, the next launch must read back unchanged.
final class StorePersistenceTests: XCTestCase {
    private func assertSameState(_ a: AppStore, _ b: AppStore, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.profile, b.profile, "profile \(message)", file: file, line: line)
        XCTAssertEqual(a.customExercises, b.customExercises, "customExercises \(message)", file: file, line: line)
        XCTAssertEqual(a.plans, b.plans, "plans \(message)", file: file, line: line)
        XCTAssertEqual(a.workouts, b.workouts, "workouts \(message)", file: file, line: line)
        XCTAssertEqual(a.activeSession, b.activeSession, "activeSession \(message)", file: file, line: line)
        XCTAssertEqual(a.history, b.history, "history \(message)", file: file, line: line)
    }

    // MARK: - Relaunch

    func testASecondStoreSeesIdenticalStateIncludingARunningWorkout() throws {
        let env = makeEnv(profile: UserProfile(gender: .female, weightKg: 58, heightCm: 166, healthSyncEnabled: true))
        let store = env.store
        let own = try XCTUnwrap(store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        store.updateCustomExercise(own.id, hint: ["Локти под кистями."])
        let legs = store.createWorkout(name: "Тренировка ног", exerciseIDs: [Ex.squat, Ex.legPress, Ex.rdl])
        let chest = store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench, own.id])
        store.setPlan(Ex.squat, to: [spec(80, 8), spec(90, 6), spec(100, 4)])
        store.setPlan(Ex.legPress, count: 3, weight: 140, reps: 12)

        // One finished workout in the history.
        store.startSession(workoutID: chest.id)
        store.completeAll(clock: env.clock)
        store.finishSession()

        // And one in the middle: sets done, a value edited, a set added, a jump, a mid-exercise swap.
        env.clock.advance(86_400)
        store.startSession(workoutID: legs.id)
        store.complete(2, clock: env.clock)
        let squat = try XCTUnwrap(store.activeSession?.exercises[0])
        store.updateSessionSet(exerciseID: squat.id, setID: squat.sets[2].id, weight: 102.5, reps: 3)
        store.swapSessionExercise(squat.id, to: Ex.bench)
        let rdl = try XCTUnwrap(store.activeSession?.exercises.last)
        store.addSessionSet(exerciseID: rdl.id)
        store.makeCurrent(rdl.id)
        store.complete(1, clock: env.clock)
        store.addSessionExercises([Ex.pullUp])

        let relaunched = env.reloaded()

        assertSameState(relaunched, store)
        XCTAssertNotNil(relaunched.activeSession)
        XCTAssertEqual(relaunched.activeSession?.doneSets, 3)
        XCTAssertEqual(relaunched.activeSession?.currentPosition, store.activeSession?.currentPosition)
        XCTAssertEqual(relaunched.activeSession?.lastCompletedPosition, store.activeSession?.lastCompletedPosition)
        XCTAssertEqual(relaunched.activeSession?.exerciseIDs, [Ex.squat, Ex.bench, Ex.legPress, Ex.rdl, Ex.pullUp])
        XCTAssertEqual(relaunched.exercise(own.id).hint, ["Локти под кистями."])

        // The relaunched app continues exactly where the first one stopped.
        env.clock.advance(60)
        store.completeCurrentSet()
        relaunched.completeCurrentSet()
        XCTAssertEqual(relaunched.activeSession, store.activeSession)
        store.undoLastSet()
        store.undoLastSet()
        relaunched.undoLastSet()
        relaunched.undoLastSet()
        XCTAssertEqual(relaunched.activeSession, store.activeSession)
    }

    func testRelaunchDoesNotRewriteHealthyData() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        let stateSaves = env.persistence.stateSaveCount
        let historySaves = env.persistence.historySaveCount

        _ = env.reloaded()

        XCTAssertEqual(env.persistence.stateSaveCount, stateSaves, "Nothing to repair, nothing to write")
        XCTAssertEqual(env.persistence.historySaveCount, historySaves)
    }

    func testFinishAfterRelaunchRecordsProgress() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        let exercise = env.store.activeSession?.exercises.first
        if let exercise {
            env.store.updateSessionSet(exerciseID: exercise.id, setID: exercise.sets[0].id, weight: 95)
        }
        env.store.complete(2, clock: env.clock)

        let relaunched = env.reloaded()
        env.clock.advance(60)
        relaunched.completeCurrentSet()
        XCTAssertNotNil(relaunched.finishSession())

        XCTAssertEqual(relaunched.planSpecs(for: Ex.squat), specs(3, 95, 10))
        XCTAssertEqual(relaunched.history.count, 1)
        XCTAssertEqual(relaunched.history.first?.doneSets, 3)
        XCTAssertEqual(env.reloaded().planSpecs(for: Ex.squat), specs(3, 95, 10))
    }

    // MARK: - Repair after load

    func testRepairDropsAnActiveSessionThatIsAlreadyInTheHistory() {
        // A crash between the two writes of "finish": history has the session, the state still calls it active.
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let id = UUID()
        let finished = finishedSession(id: id, start: start, done: [(Ex.squat, specs(3, 100, 5))])
        var stillActive = finished
        stillActive.finishedAt = nil
        stillActive.cursorExerciseID = stillActive.exercises.first?.id
        let persistence = MemoryPersistence(
            state: PersistedState(profile: UserProfile(gender: .male), activeSession: stillActive),
            history: [finished]
        )

        let store = AppStore(persistence: persistence)

        XCTAssertNil(store.activeSession, "The workout must not be offered for finishing a second time")
        XCTAssertEqual(store.history.map(\.id), [id])
        XCTAssertNil(persistence.state?.activeSession, "The repair is written back")
        XCTAssertEqual(persistence.state?.profile, UserProfile(gender: .male))
    }

    func testACrashBetweenTheTwoWritesOfFinishStillRemembersTheProgress() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        env.store.startSession(workoutID: legs.id)
        let squat = try XCTUnwrap(env.store.activeSession?.exercises.first)
        env.store.updateSessionSet(exerciseID: squat.id, setID: squat.sets[0].id, weight: 110)
        env.store.addSessionSet(exerciseID: squat.id)
        env.store.complete(4, clock: env.clock)   // the whole squat, nothing of the leg press

        // "Finish" writes the history file and then the state file. The app dies between the two.
        let stateOnDisk = env.persistence.state
        XCTAssertNotNil(env.store.finishSession())
        let finishedAt = env.clock.now
        env.persistence.state = stateOnDisk
        XCTAssertNotNil(env.persistence.state?.activeSession)
        XCTAssertEqual(env.persistence.state?.plans[Ex.squat]?.map(\.spec), specs(3, 100, 5))

        let relaunched = env.reloaded()

        XCTAssertNil(relaunched.activeSession)
        XCTAssertEqual(relaunched.history.count, 1)
        XCTAssertEqual(relaunched.planSpecs(for: Ex.squat), specs(4, 110, 5), "What was done is remembered although the state was never written")
        XCTAssertEqual(relaunched.planSpecs(for: Ex.legPress), specs(3, 0, 10), "Not performed: untouched")
        XCTAssertEqual(relaunched.workout(legs.id)?.lastPerformedAt, finishedAt)
        XCTAssertEqual(env.persistence.state?.plans[Ex.squat]?.map(\.spec), specs(4, 110, 5), "The repair is written back")
        XCTAssertNil(env.persistence.state?.activeSession)

        // The next launch has nothing left to repair, and the next workout starts from the remembered sets.
        let saves = env.persistence.stateSaveCount
        let third = env.reloaded()
        XCTAssertEqual(env.persistence.stateSaveCount, saves)
        XCTAssertEqual(third.plans, relaunched.plans)
        XCTAssertTrue(third.startSession(workoutID: legs.id))
        XCTAssertEqual(third.activeSession?.specs(at: 0), specs(4, 110, 5))
    }

    func testRepairAfterACrashKeepsPlansOfSwappedHalves() throws {
        // Same crash, but the session contains a mid-exercise swap: the number of sets of its halves must not become plans.
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 4, weight: 80, reps: 8)
        env.store.setPlan(Ex.legPress, count: 3, weight: 140, reps: 12)
        env.store.startSession(workoutID: legs.id)
        env.store.complete(2, clock: env.clock)
        env.store.swapSessionExercise(try XCTUnwrap(env.store.activeSession?.exercises.first?.id), to: Ex.legPress)
        env.store.complete(2, clock: env.clock)
        let stateOnDisk = env.persistence.state
        XCTAssertNotNil(env.store.finishSession())
        env.persistence.state = stateOnDisk

        let relaunched = env.reloaded()

        XCTAssertNil(relaunched.activeSession)
        XCTAssertEqual(relaunched.planSpecs(for: Ex.squat), specs(4, 80, 8))
        XCTAssertEqual(relaunched.planSpecs(for: Ex.legPress), specs(3, 140, 12))
        XCTAssertEqual(relaunched.plans.mapValues { $0.map(\.spec) }, env.store.plans.mapValues { $0.map(\.spec) }, "Exactly what the first launch had in memory")
    }

    func testRepairDropsAnActiveSessionThatIsMarkedFinished() {
        let finished = finishedSession(start: Date(timeIntervalSince1970: 1_700_000_000), done: [(Ex.squat, specs(3, 100, 5))])
        let persistence = MemoryPersistence(state: PersistedState(activeSession: finished))

        let store = AppStore(persistence: persistence)

        XCTAssertNil(store.activeSession)
        XCTAssertNil(persistence.state?.activeSession)
        XCTAssertTrue(store.history.isEmpty)
    }

    func testRepairDropsAnActiveSessionWithoutExercises() {
        let empty = WorkoutSession(workoutID: nil, title: "Пусто", startedAt: Date(timeIntervalSince1970: 1_700_000_000), exercises: [])
        let persistence = MemoryPersistence(state: PersistedState(activeSession: empty))

        let store = AppStore(persistence: persistence)

        XCTAssertNil(store.activeSession)
        XCTAssertNil(persistence.state?.activeSession)
    }

    func testAHealthyActiveSessionSurvivesTheRepair() {
        var running = makeLegSession(sets: 2)
        running.complete(3)
        let other = finishedSession(start: Date(timeIntervalSince1970: 1_700_000_000), done: [(Ex.squat, specs(3, 100, 5))])
        let persistence = MemoryPersistence(state: PersistedState(activeSession: running), history: [other])

        let store = AppStore(persistence: persistence)

        XCTAssertEqual(store.activeSession, running)
        XCTAssertEqual(persistence.stateSaveCount, 0)
    }

    func testRepairCreatesMissingPlansForWorkoutExercises() {
        let workout = Workout(
            name: "Ноги",
            entries: [WorkoutEntry(exerciseID: Ex.squat), WorkoutEntry(exerciseID: Ex.legPress)],
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let persistence = MemoryPersistence(state: PersistedState(
            plans: [Ex.squat: [PlanSet(weight: 100, reps: 5)], Ex.legPress: []],
            workouts: [workout]
        ))

        let store = AppStore(persistence: persistence)

        XCTAssertEqual(store.planSpecs(for: Ex.squat), [spec(100, 5)], "An existing plan is kept")
        XCTAssertTrue(store.hasPlan(for: Ex.legPress))
        XCTAssertEqual(store.planSpecs(for: Ex.legPress), specs(3, 0, 10))
        XCTAssertEqual(persistence.state?.plans[Ex.legPress]?.map(\.spec), specs(3, 0, 10))
        XCTAssertEqual(store.workouts, [workout])
    }

    func testLoadOrdersHistoryNewestFirstAndIgnoresUnfinishedSessions() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let first = finishedSession(start: start, done: [(Ex.squat, specs(1, 100, 5))])
        let second = finishedSession(start: start.addingTimeInterval(86_400), done: [(Ex.squat, specs(1, 105, 5))])
        let third = finishedSession(start: start.addingTimeInterval(2 * 86_400), done: [(Ex.squat, specs(1, 110, 5))])
        let unfinished = makeLegSession()
        let persistence = MemoryPersistence(history: [second, unfinished, third, first])

        let store = AppStore(persistence: persistence)

        XCTAssertEqual(store.history.map(\.id), [third.id, second.id, first.id])
        XCTAssertEqual(store.stats(for: Ex.squat).points.map(\.topWeight), [100, 105, 110])
    }

    func testStateWithoutAnyKeysLoadsAsEmpty() throws {
        let state = try JSONDecoder().decode(PersistedState.self, from: Data("{}".utf8))
        XCTAssertEqual(state, PersistedState())
        XCTAssertEqual(state.schemaVersion, PersistedState.currentSchemaVersion)

        let store = AppStore(persistence: MemoryPersistence(state: state))
        XCTAssertFalse(store.isOnboarded)
        XCTAssertTrue(store.workouts.isEmpty)
    }

    func testExercisesWithUnknownEnumValuesStillLoad() throws {
        let json = #"{"id": "custom-1", "name": "Тяга на гребном тренажёре", "muscle": "forearms", "equipment": "rowing-machine"}"#
        let exercise = try JSONDecoder().decode(ExerciseDef.self, from: Data(json.utf8))

        XCTAssertEqual(exercise.muscle, .other)
        XCTAssertEqual(exercise.equipment, .other)
        XCTAssertEqual(exercise.pattern, "")
        XCTAssertEqual(exercise.hint, [])
        XCTAssertTrue(exercise.isCustom)
        XCTAssertFalse(exercise.isArchived)
        XCTAssertFalse(exercise.isBodyweight)
    }

    // MARK: - Reset

    func testResetAllDataErasesEverything() throws {
        let env = makeEnv()
        let store = env.store
        _ = try XCTUnwrap(store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        let legs = store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        store.startSession(workoutID: legs.id)
        store.completeAll(clock: env.clock)
        store.finishSession()
        store.startSession(workoutID: legs.id)
        store.complete(1, clock: env.clock)

        store.resetAllData()

        XCTAssertFalse(store.isOnboarded, "The app returns to onboarding")
        XCTAssertNil(store.profile)
        XCTAssertTrue(store.customExercises.isEmpty)
        XCTAssertTrue(store.plans.isEmpty)
        XCTAssertTrue(store.workouts.isEmpty)
        XCTAssertNil(store.activeSession)
        XCTAssertTrue(store.history.isEmpty)
        XCTAssertEqual(store.allExercises, ExerciseCatalog.builtIn)
        XCTAssertEqual(store.planSpecs(for: Ex.squat), specs(3, 0, 10))
        XCTAssertTrue(store.stats(for: Ex.squat).isEmpty)

        XCTAssertEqual(env.persistence.state, PersistedState())
        XCTAssertTrue(env.persistence.history.isEmpty)

        let relaunched = env.reloaded()
        XCTAssertFalse(relaunched.isOnboarded)
        XCTAssertTrue(relaunched.history.isEmpty)
        XCTAssertTrue(relaunched.workouts.isEmpty)

        // The app is usable again after the reset.
        store.completeOnboarding(UserProfile(gender: .female))
        let again = store.createWorkout(name: "", exerciseIDs: [Ex.squat])
        XCTAssertEqual(again.name, "Тренировка 1")
        XCTAssertTrue(store.startSession(workoutID: again.id))
    }

    // MARK: - Every mutation is persisted

    /// Random user actions across the whole store. After each one a "relaunched" store must be identical,
    /// and the product rules must hold.
    func testRandomUsageIsAlwaysPersistedAndConsistent() {
        for seed in 1...25 {
            runRandomUsage(seed: UInt64(seed), steps: 160)
        }
    }

    private func runRandomUsage(seed: UInt64, steps: Int) {
        var rng = SeededGenerator(seed: seed &* 7_919)
        let env = makeEnv()
        let store = env.store
        let pool = [Ex.squat, Ex.legPress, Ex.rdl, Ex.bench, Ex.latPulldown, Ex.pullUp]
        var log: [String] = []
        var finishedCallbacks = 0
        store.onSessionFinished = { _ in finishedCallbacks += 1 }

        func context() -> String {
            "seed \(seed), actions: \(log.suffix(10).joined(separator: " → "))"
        }
        /// What the picker can offer: built-in exercises and the user's own ones that are not archived.
        func anyExerciseID() -> String {
            let ids = pool + store.customExercises.filter { !$0.isArchived }.map(\.id)
            return ids.randomElement(using: &rng) ?? Ex.squat
        }
        func someExerciseIDs(_ range: ClosedRange<Int>) -> [String] {
            (0..<Int.random(in: range, using: &rng)).map { _ in anyExerciseID() }
        }
        func randomWeight() -> Double {
            Double(Int.random(in: 0...80, using: &rng)) * 2.5
        }

        for _ in 0..<steps {
            env.clock.advance(Double(Int.random(in: 20...4_000, using: &rng)))
            let roll = Int.random(in: 0..<100, using: &rng)

            switch roll {
            case 0..<6:
                log.append("createWorkout")
                store.createWorkout(name: Bool.random(using: &rng) ? "" : "План \(Int.random(in: 1...5, using: &rng))", exerciseIDs: someExerciseIDs(0...4))

            case 6..<9:
                guard let workout = store.workouts.randomElement(using: &rng) else { continue }
                switch Int.random(in: 0..<4, using: &rng) {
                case 0:
                    log.append("renameWorkout")
                    store.renameWorkout(workout.id, to: Bool.random(using: &rng) ? "  " : "Новое имя \(Int.random(in: 1...9, using: &rng))")
                case 1:
                    log.append("duplicateWorkout")
                    store.duplicateWorkout(workout.id)
                case 2:
                    log.append("deleteWorkout")
                    store.deleteWorkout(workout.id)
                default:
                    log.append("moveWorkouts")
                    store.moveWorkouts(
                        fromOffsets: IndexSet(integer: Int.random(in: 0..<store.workouts.count, using: &rng)),
                        toOffset: Int.random(in: 0...store.workouts.count, using: &rng)
                    )
                }

            case 9..<17:
                guard let workout = store.workouts.randomElement(using: &rng) else { continue }
                switch Int.random(in: 0..<5, using: &rng) {
                case 0:
                    log.append("addExercises")
                    store.addExercises(someExerciseIDs(1...3), toWorkout: workout.id)
                case 1:
                    guard let entry = workout.entries.randomElement(using: &rng) else { continue }
                    log.append("removeEntry")
                    store.removeEntry(entry.id, fromWorkout: workout.id)
                case 2:
                    log.append("removeEntriesAtOffsets")
                    store.removeEntries(atOffsets: IndexSet(integer: Int.random(in: 0...5, using: &rng)), fromWorkout: workout.id)
                case 3:
                    guard !workout.entries.isEmpty else { continue }
                    log.append("moveEntries")
                    store.moveEntries(
                        inWorkout: workout.id,
                        fromOffsets: IndexSet(integer: Int.random(in: 0..<workout.entries.count, using: &rng)),
                        toOffset: Int.random(in: 0...workout.entries.count, using: &rng)
                    )
                default:
                    guard let entry = workout.entries.randomElement(using: &rng) else { continue }
                    log.append("replaceEntry")
                    store.replaceEntry(entry.id, inWorkout: workout.id, with: anyExerciseID())
                }

            case 17..<25:
                let exerciseID = anyExerciseID()
                let plan = store.plan(for: exerciseID)
                switch Int.random(in: 0..<4, using: &rng) {
                case 0:
                    log.append("updatePlanSet")
                    let setID = Int.random(in: 0..<6, using: &rng) == 0 ? UUID() : (plan.randomElement(using: &rng)?.id ?? UUID())
                    store.updatePlanSet(
                        exerciseID: exerciseID,
                        setID: setID,
                        weight: Bool.random(using: &rng) ? randomWeight() : nil,
                        reps: Bool.random(using: &rng) ? Int.random(in: 1...20, using: &rng) : nil
                    )
                case 1:
                    log.append("updatePlanSet(same)")
                    if let set = plan.randomElement(using: &rng) {
                        store.updatePlanSet(exerciseID: exerciseID, setID: set.id, weight: set.weight, reps: set.reps)
                    }
                case 2:
                    log.append("addPlanSet")
                    store.addPlanSet(exerciseID: exerciseID)
                default:
                    log.append("removePlanSet")
                    let setID = Int.random(in: 0..<6, using: &rng) == 0 ? UUID() : (plan.randomElement(using: &rng)?.id ?? UUID())
                    store.removePlanSet(exerciseID: exerciseID, setID: setID)
                }

            case 25..<29:
                switch Int.random(in: 0..<3, using: &rng) {
                case 0:
                    log.append("createCustomExercise")
                    store.createCustomExercise(
                        name: "Своё упражнение \(Int.random(in: 1...4, using: &rng))",
                        muscle: MuscleGroup.allCases.randomElement(using: &rng) ?? .other,
                        equipment: Equipment.allCases.randomElement(using: &rng) ?? .other
                    )
                case 1:
                    guard let own = store.customExercises.randomElement(using: &rng) else { continue }
                    log.append("updateCustomExercise")
                    store.updateCustomExercise(own.id, muscle: MuscleGroup.allCases.randomElement(using: &rng), hint: ["Подсказка \(Int.random(in: 1...3, using: &rng))"])
                default:
                    guard let own = store.customExercises.randomElement(using: &rng) else { continue }
                    log.append("archiveCustomExercise")
                    store.archiveCustomExercise(own.id)
                }

            case 29..<35:
                guard let workout = store.workouts.randomElement(using: &rng) else { continue }
                log.append("startSession")
                let hadSession = store.activeSession != nil
                let started = store.startSession(workoutID: workout.id)
                XCTAssertEqual(started, !hadSession && !workout.entries.isEmpty, context())
                if started, let session = store.activeSession {
                    // THE CORE RULE: every exercise starts with its remembered sets.
                    XCTAssertEqual(session.exerciseIDs, workout.exerciseIDs, context())
                    for exercise in session.exercises {
                        XCTAssertEqual(exercise.sets.map(\.spec), store.planSpecs(for: exercise.exerciseID), context())
                    }
                }

            case 35..<60:
                log.append("complete")
                store.completeCurrentSet()

            case 60..<67:
                log.append("undo")
                store.undoLastSet()

            case 67..<75:
                guard let exercise = store.activeSession?.exercises.randomElement(using: &rng),
                      let set = exercise.sets.randomElement(using: &rng) else { continue }
                log.append("updateSessionSet")
                store.updateSessionSet(
                    exerciseID: exercise.id,
                    setID: set.id,
                    weight: Bool.random(using: &rng) ? randomWeight() : nil,
                    reps: Bool.random(using: &rng) ? Int.random(in: 1...20, using: &rng) : nil
                )

            case 75..<80:
                guard let exercise = store.activeSession?.exercises.randomElement(using: &rng) else { continue }
                if Bool.random(using: &rng) {
                    log.append("addSessionSet")
                    store.addSessionSet(exerciseID: exercise.id)
                } else if let set = exercise.sets.randomElement(using: &rng) {
                    log.append("removeSessionSet")
                    store.removeSessionSet(exerciseID: exercise.id, setID: set.id)
                }

            case 80..<84:
                guard let exercise = store.activeSession?.exercises.randomElement(using: &rng) else { continue }
                if Bool.random(using: &rng) {
                    log.append("swapSessionExercise")
                    store.swapSessionExercise(exercise.id, to: anyExerciseID())
                } else {
                    log.append("makeCurrent")
                    store.makeCurrent(exercise.id)
                }

            case 84..<88:
                guard let session = store.activeSession else { continue }
                if Bool.random(using: &rng) {
                    log.append("addSessionExercises")
                    store.addSessionExercises(someExerciseIDs(1...2))
                } else if session.exercises.count > 1, let exercise = session.exercises.randomElement(using: &rng) {
                    // The very last exercise is kept: an empty session is dropped on relaunch by design.
                    log.append("removeSessionExercise")
                    store.removeSessionExercise(exercise.id)
                }

            case 88..<94:
                guard let session = store.activeSession else { continue }
                log.append("finishSession")
                let plansBefore = store.plans
                let historyBefore = store.history
                let callbacksBefore = finishedCallbacks
                let summary = store.finishSession()

                XCTAssertNil(store.activeSession, context())
                if session.doneSets == 0 {
                    XCTAssertNil(summary, context())
                    XCTAssertEqual(store.history, historyBefore, context())
                    XCTAssertEqual(store.plans, plansBefore, "Nothing done, nothing remembered. \(context())")
                    XCTAssertEqual(finishedCallbacks, callbacksBefore, context())
                } else {
                    XCTAssertEqual(summary?.doneSets, session.doneSets, context())
                    XCTAssertEqual(store.history.count, historyBefore.count + 1, context())
                    XCTAssertEqual(store.history.first?.id, session.id, context())
                    XCTAssertEqual(store.history.first?.finishedAt, session.endDate(finishingAt: env.clock.now), context())
                    XCTAssertEqual(finishedCallbacks, callbacksBefore + 1, context())
                    assertPlansFollowTheSession(session, store: store, plansBefore: plansBefore, context: context())
                }

            case 94..<96:
                log.append("discardSession")
                let plansBefore = store.plans
                let historyBefore = store.history
                store.discardSession()
                XCTAssertNil(store.activeSession, context())
                XCTAssertEqual(store.plans, plansBefore, context())
                XCTAssertEqual(store.history, historyBefore, context())

            case 96..<98:
                guard let session = store.history.randomElement(using: &rng) else { continue }
                log.append("deleteHistorySession")
                store.deleteHistorySession(session.id)

            case 98:
                log.append("updateProfile")
                store.updateProfile { $0.weightKg = Double(Int.random(in: 50...110, using: &rng)) }

            default:
                guard Int.random(in: 0..<4, using: &rng) == 0 else { continue }
                log.append("resetAllData")
                store.resetAllData()
                store.completeOnboarding(UserProfile(gender: .female, weightKg: 60))
            }

            assertSameState(env.reloaded(), store, context())
            assertStoreInvariants(store, context: context())
        }
    }

    /// THE CORE RULE after a finished workout, for the unambiguous cases.
    private func assertPlansFollowTheSession(_ session: WorkoutSession, store: AppStore, plansBefore: [String: [PlanSet]], context: String) {
        var blocksByExercise: [String: [SessionExercise]] = [:]
        for exercise in session.exercises {
            blocksByExercise[exercise.exerciseID, default: []].append(exercise)
        }

        for (exerciseID, blocks) in blocksByExercise {
            let started = blocks.filter(\.isStarted)
            if started.isEmpty {
                XCTAssertEqual(store.plans[exerciseID], plansBefore[exerciseID], "\(exerciseID) was not performed: its plan must stay. \(context)")
            } else if blocks.count == 1, let only = started.first, only.updatesPlan {
                XCTAssertEqual(store.planSpecs(for: exerciseID), only.sets.map(\.spec), "\(exerciseID): the plan must equal what was done. \(context)")
            } else if started.allSatisfy({ !$0.updatesPlan }), let before = plansBefore[exerciseID], !before.isEmpty {
                let done = started.flatMap(\.doneSets).map(\.spec)
                let plan = store.planSpecs(for: exerciseID)
                if before.map(\.spec) != AppStore.defaultPlanSpecs {
                    XCTAssertEqual(plan.count, before.count, "\(exerciseID): a part of the sets must not change their number. \(context)")
                }
                XCTAssertTrue(plan.contains { done.contains($0) } || done.count > plan.count, "\(exerciseID): what was lifted must be remembered. \(context)")
            }
            XCTAssertTrue(store.hasPlan(for: exerciseID) || started.isEmpty, "\(exerciseID) was performed and must be remembered. \(context)")
        }
        // Exercises that were not part of the workout are never touched.
        for (exerciseID, plan) in plansBefore where blocksByExercise[exerciseID] == nil {
            XCTAssertEqual(store.plans[exerciseID], plan, context)
        }
    }

    private func assertStoreInvariants(_ store: AppStore, context: String) {
        // History: finished sessions, newest first.
        XCTAssertTrue(store.history.allSatisfy(\.isFinished), context)
        XCTAssertEqual(store.history.map(\.startedAt), store.history.map(\.startedAt).sorted(by: >), context)
        XCTAssertEqual(Set(store.history.map(\.id)).count, store.history.count, context)

        // Workouts: unique exercises, a plan for each, and a truthful "last performed" date.
        for workout in store.workouts {
            XCTAssertFalse(workout.name.isEmpty, context)
            XCTAssertLessThanOrEqual(workout.name.count, Limits.maxNameLength, context)
            XCTAssertEqual(Set(workout.exerciseIDs).count, workout.exerciseIDs.count, "An exercise twice in '\(workout.name)'. \(context)")
            for exerciseID in workout.exerciseIDs {
                XCTAssertTrue(store.hasPlan(for: exerciseID), context)
                XCTAssertFalse(store.exercise(exerciseID).isArchived, "Archived exercise left in a workout. \(context)")
            }
            let lastFinish = store.history.filter { $0.workoutID == workout.id }.compactMap(\.finishedAt).max()
            XCTAssertEqual(workout.lastPerformedAt, lastFinish, "lastPerformedAt of '\(workout.name)'. \(context)")
        }
        XCTAssertEqual(Set(store.workouts.map(\.id)).count, store.workouts.count, context)

        // Plans are always usable.
        for (exerciseID, plan) in store.plans {
            XCTAssertFalse(plan.isEmpty, "Empty stored plan for \(exerciseID). \(context)")
            XCTAssertLessThanOrEqual(plan.count, Limits.maxSetsPerExercise, context)
            XCTAssertEqual(Set(plan.map(\.id)).count, plan.count, "Duplicate plan set ids for \(exerciseID). \(context)")
            for set in plan {
                XCTAssertTrue((0...Limits.maxWeight).contains(set.weight), context)
                XCTAssertTrue((1...Limits.maxReps).contains(set.reps), context)
            }
        }

        // The running workout.
        if let session = store.activeSession {
            XCTAssertFalse(session.isFinished, context)
            XCTAssertFalse(store.history.contains { $0.id == session.id }, context)
            XCTAssertEqual(session.cursorExerciseID, session.currentExercise?.id, context)
            for exercise in session.exercises {
                XCTAssertFalse(exercise.sets.isEmpty, context)
                XCTAssertLessThanOrEqual(exercise.sets.count, Limits.maxSetsPerExercise, context)
            }
        }
    }
}
