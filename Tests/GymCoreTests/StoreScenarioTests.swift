import XCTest
@testable import GymCore

/// Less obvious paths through the store that a real user will find sooner or later.
final class StoreScenarioTests: XCTestCase {
    private func sessionExercise(_ store: AppStore, _ index: Int, file: StaticString = #filePath, line: UInt = #line) -> SessionExercise {
        guard let session = store.activeSession, session.exercises.indices.contains(index) else {
            XCTFail("No session exercise at \(index)", file: file, line: line)
            return SessionExercise(exerciseID: "", sets: [])
        }
        return session.exercises[index]
    }

    private func edit(_ store: AppStore, exercise e: Int, set s: Int, weight: Double? = nil, reps: Int? = nil) {
        let exercise = sessionExercise(store, e)
        store.updateSessionSet(exerciseID: exercise.id, setID: exercise.sets[s].id, weight: weight, reps: reps)
    }

    // MARK: - The same exercise on two cards

    func testAnExerciseOnTwoCardsIsRememberedAsOneOfThemNeverAMix() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        env.store.setPlan(Ex.legPress, count: 3, weight: 140, reps: 12)
        env.store.startSession(workoutID: workout.id)

        // The rack is busy: squat is swapped for the leg press, which is already in the workout.
        env.store.swapSessionExercise(sessionExercise(env.store, 0).id, to: Ex.legPress)
        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.legPress, Ex.legPress])
        edit(env.store, exercise: 0, set: 0, weight: 150)
        edit(env.store, exercise: 1, set: 0, weight: 160, reps: 10)
        env.store.completeAll(clock: env.clock)
        XCTAssertNotNil(env.store.finishSession())

        let remembered = env.store.planSpecs(for: Ex.legPress)
        XCTAssertTrue(
            remembered == specs(3, 150, 12) || remembered == specs(3, 160, 10),
            "The plan must be one of the performed cards, got \(remembered)"
        )
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 100, 5), "The replaced squat keeps its plan")

        let stats = env.store.stats(for: Ex.legPress)
        XCTAssertEqual(stats.sessionsCount, 1, "Two cards of one exercise are one entry in the statistics")
        XCTAssertEqual(stats.last?.sets, specs(3, 150, 12) + specs(3, 160, 10))
        XCTAssertEqual(stats.bestWeight, 160)
        XCTAssertEqual(env.store.recentExerciseIDs(), [Ex.legPress])
    }

    func testAnExerciseAddedAgainButNotPerformedDoesNotResetWhatWasDone() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        env.store.startSession(workoutID: workout.id)
        edit(env.store, exercise: 0, set: 0, weight: 110)
        env.store.completeAll(clock: env.clock)

        // "One more round of squats"… and then no time left for it.
        env.store.addSessionExercises([Ex.squat])
        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.squat, Ex.squat], "A finished exercise can be added again")
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(3, 100, 5), "It comes with the plan remembered before this workout")
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 110, 5))
        XCTAssertEqual(env.store.stats(for: Ex.squat).last?.sets, specs(3, 110, 5))
        XCTAssertEqual(env.store.history.first?.doneSets, 3)
        XCTAssertEqual(env.store.history.first?.totalSets, 6)
    }

    func testAddingAnExerciseTwiceInARowAddsOneCard() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)

        env.store.addSessionExercises([Ex.bench])
        env.store.addSessionExercises([Ex.bench])

        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.squat, Ex.bench])
    }

    // MARK: - The rule, from other angles

    func testADuplicatedWorkoutStartsWithTheRememberedSets() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.startSession(workoutID: legs.id)
        edit(env.store, exercise: 0, set: 0, weight: 100, reps: 6)
        env.store.addSessionSet(exerciseID: sessionExercise(env.store, 0).id)
        edit(env.store, exercise: 1, set: 0, weight: 180)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()

        let copy = try XCTUnwrap(env.store.duplicateWorkout(legs.id))
        env.clock.advance(86_400)
        XCTAssertTrue(env.store.startSession(workoutID: copy.id))

        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(4, 100, 6))
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(3, 180, 10))
        XCTAssertEqual(env.store.activeSession?.title, "Ноги (копия)")
    }

    func testAnExerciseRemovedFromAWorkoutAndAddedBackKeepsItsPlan() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.setPlan(Ex.squat, to: [spec(100, 5), spec(110, 3), spec(120, 1)])
        let plan = env.store.plan(for: Ex.squat)

        env.store.removeEntry(workout.entries[0].id, fromWorkout: workout.id)
        env.store.addExercises([Ex.squat], toWorkout: workout.id)

        XCTAssertEqual(env.store.workout(workout.id)?.exerciseIDs, [Ex.legPress, Ex.squat])
        XCTAssertEqual(env.store.plan(for: Ex.squat), plan)
        XCTAssertTrue(env.store.startSession(workoutID: workout.id))
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), [spec(100, 5), spec(110, 3), spec(120, 1)])
    }

    func testWhatWasDoneWinsOverAPlanEditedDuringTheWorkout() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        env.store.setPlan(Ex.legPress, count: 3, weight: 140, reps: 12)
        env.store.startSession(workoutID: workout.id)

        // While the workout is running both plans are changed by hand (e.g. from the workout screen).
        env.store.setPlan(Ex.squat, count: 5, weight: 60, reps: 12)
        env.store.setPlan(Ex.legPress, count: 2, weight: 200, reps: 6)
        env.store.complete(3, clock: env.clock)   // the squat as it was when the workout started
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 100, 5), "Performed: the plan is what was really done last time")
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(2, 200, 6), "Not performed: the manual edit stays")
    }

    func testThePlanSurvivesDeletingEveryWorkoutThatUsedTheExercise() {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: legs.id)
        edit(env.store, exercise: 0, set: 0, weight: 120, reps: 4)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()
        env.store.deleteWorkout(legs.id)
        XCTAssertTrue(env.store.workouts.isEmpty)

        // Months later the exercise is picked again for a brand-new workout.
        env.clock.advance(90 * 86_400)
        let fresh = env.reloaded()
        let newWorkout = fresh.createWorkout(name: "", exerciseIDs: [Ex.bench, Ex.squat])
        XCTAssertTrue(fresh.startSession(workoutID: newWorkout.id))

        XCTAssertEqual(fresh.activeSession?.specs(at: 1), specs(3, 120, 4))
        XCTAssertEqual(fresh.activeSession?.specs(at: 0), specs(3, 0, 10))
        XCTAssertEqual(fresh.recentExerciseIDs(), [Ex.squat])
    }

    func testAddedWeightOfABodyweightExerciseIsRemembered() {
        let env = makeEnv()
        let back = env.store.createWorkout(name: "Спина", exerciseIDs: [Ex.pullUp])
        XCTAssertEqual(
            Fmt.planSummary(env.store.planSpecs(for: Ex.pullUp), bodyweight: env.store.isBodyweight(Ex.pullUp)),
            "Свой вес × 10 · 3 подхода"
        )

        env.store.startSession(workoutID: back.id)
        edit(env.store, exercise: 0, set: 0, weight: 10, reps: 6)
        env.store.removeSessionSet(exerciseID: sessionExercise(env.store, 0).id, setID: sessionExercise(env.store, 0).sets[2].id)
        env.store.completeAll(clock: env.clock)
        let summary = env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.pullUp), specs(2, 10, 6))
        XCTAssertEqual(
            Fmt.planSummary(env.store.planSpecs(for: Ex.pullUp), bodyweight: env.store.isBodyweight(Ex.pullUp)),
            "+10 кг × 6 · 2 подхода"
        )
        let lifted: Double = 2 * 6 * (80 + 10)
        XCTAssertEqual(summary?.volumeKg, lifted, "Body weight from the profile plus the plates")

        env.clock.advance(86_400)
        env.store.startSession(workoutID: back.id)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(2, 10, 6))
    }

    func testRenamingACustomExerciseKeepsItsPlanAndHistory() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        let chest = env.store.createWorkout(name: "Грудь", exerciseIDs: [own.id])
        env.store.startSession(workoutID: chest.id)
        edit(env.store, exercise: 0, set: 0, weight: 55)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()

        env.store.updateCustomExercise(own.id, name: "Жим в хаммере сидя", equipment: .bodyweight)

        XCTAssertEqual(env.store.exercise(own.id).name, "Жим в хаммере сидя")
        XCTAssertEqual(env.store.planSpecs(for: own.id), specs(3, 55, 10))
        XCTAssertEqual(env.store.stats(for: own.id).bestWeight, 55)
        XCTAssertEqual(env.store.workout(chest.id)?.exerciseIDs, [own.id])
        XCTAssertTrue(env.store.isBodyweight(own.id), "The new equipment is used from now on")
        XCTAssertEqual(env.reloaded().exercise(own.id).name, "Жим в хаммере сидя")
    }

    // MARK: - Odd moments

    func testAnEmptiedSessionIsNotRestoredAfterRelaunch() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        env.store.removeSessionExercise(sessionExercise(env.store, 0).id)
        XCTAssertEqual(env.store.activeSession?.exercises.count, 0)

        let relaunched = env.reloaded()

        XCTAssertNil(relaunched.activeSession, "Nothing to continue")
        XCTAssertTrue(relaunched.history.isEmpty)
        XCTAssertEqual(relaunched.planSpecs(for: Ex.squat), specs(3, 100, 5))
        XCTAssertTrue(relaunched.startSession(workoutID: workout.id))
    }

    func testAnEmptiedSessionCanBeFilledAgain() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.removeSessionExercise(sessionExercise(env.store, 0).id)

        env.store.addSessionExercises([Ex.bench])

        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.bench])
        XCTAssertEqual(env.store.activeSession?.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        env.store.complete(1, clock: env.clock)
        XCTAssertNotNil(env.store.finishSession())
        XCTAssertEqual(env.store.history.first?.exerciseIDs, [Ex.bench])
        XCTAssertNotNil(env.store.workout(workout.id)?.lastPerformedAt)
    }

    func testStartingAnotherWorkoutRightAfterFinishing() {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let back = env.store.createWorkout(name: "Спина", exerciseIDs: [Ex.pullUp])
        env.store.startSession(workoutID: legs.id)
        env.store.complete(1, clock: env.clock)
        let firstID = env.store.activeSession?.id
        env.store.finishSession()

        XCTAssertTrue(env.store.startSession(workoutID: back.id))

        XCTAssertNotEqual(env.store.activeSession?.id, firstID)
        XCTAssertEqual(env.store.activeSession?.doneSets, 0)
        XCTAssertEqual(env.store.activeSession?.completionCounter, 0)
        XCTAssertEqual(env.store.activeSession?.title, "Спина")
        XCTAssertEqual(env.store.history.count, 1)
    }

    func testDeletingHistoryWhileAWorkoutIsRunningKeepsTheWorkout() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: legs.id)
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()
        env.clock.advance(86_400)
        env.store.startSession(workoutID: legs.id)
        env.store.complete(2, clock: env.clock)
        let running = env.store.activeSession

        env.store.deleteHistorySession(try XCTUnwrap(env.store.history.first?.id))

        XCTAssertEqual(env.store.activeSession, running)
        XCTAssertNil(env.store.workout(legs.id)?.lastPerformedAt)
        XCTAssertNotNil(env.store.finishSession())
        XCTAssertEqual(env.store.workout(legs.id)?.lastPerformedAt, env.clock.now)
        XCTAssertTrue(env.store.summary(for: try XCTUnwrap(env.store.history.first)).records.isEmpty, "The earlier result is gone: nothing to beat")
    }

    func testPlanEditorIdsStayValidWhenTheDefaultPlanBecomesReal() {
        // The exercise screen shows the default sets of a never used exercise and edits them one after another
        // with the ids it got before the first edit.
        let env = makeEnv()
        let shown = env.store.plan(for: Ex.bench)

        env.store.updatePlanSet(exerciseID: Ex.bench, setID: shown[0].id, weight: 60)
        env.store.updatePlanSet(exerciseID: Ex.bench, setID: shown[2].id, reps: 6)
        env.store.removePlanSet(exerciseID: Ex.bench, setID: shown[1].id)

        XCTAssertEqual(env.store.plan(for: Ex.bench).map(\.id), [shown[0].id, shown[2].id])
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), [spec(60, 10), spec(60, 6)])
        XCTAssertEqual(env.reloaded().plan(for: Ex.bench), env.store.plan(for: Ex.bench))
    }
}
