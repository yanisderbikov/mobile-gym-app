import XCTest
@testable import GymCore

/// "Same weight and same number of sets as last time" in the less obvious paths, and workouts closed too late.
final class RememberedSetsTests: XCTestCase {
    private func edit(_ store: AppStore, _ e: Int, _ s: Int, weight: Double? = nil, reps: Int? = nil) throws {
        let exercise = try XCTUnwrap(store.activeSession?.exercises[e])
        store.updateSessionSet(exerciseID: exercise.id, setID: exercise.sets[s].id, weight: weight, reps: reps)
    }

    // MARK: Swap in the middle of an exercise

    func testBothHalvesOfASwapRememberTheLiftedWeightAndKeepTheirNumberOfSets() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.store.setPlan(Ex.bench, count: 3, weight: 50, reps: 10)
        env.store.setPlan(Ex.legPress, count: 4, weight: 20, reps: 10)
        env.store.startSession(workoutID: workout.id)
        try edit(env.store, 0, 0, weight: 55)
        env.store.complete(1, clock: env.clock)
        env.store.swapSessionExercise(try XCTUnwrap(env.store.activeSession?.exercises[0].id), to: Ex.legPress)
        try edit(env.store, 1, 0, weight: 24, reps: 8)
        env.store.complete(2, clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 55, 10))
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(4, 24, 8))
    }

    func testAnAnalogThatOnlyHadTheDefaultPlanRemembersItsWeight() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.store.createWorkout(name: "Другая", exerciseIDs: [Ex.legPress])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(2, clock: env.clock)
        env.store.swapSessionExercise(try XCTUnwrap(env.store.activeSession?.exercises[0].id), to: Ex.legPress)
        try edit(env.store, 1, 0, weight: 120)
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(3, 120, 10), "Not one leftover set, and not 0 kg")
    }

    func testAPyramidKeepsTheSetsThatWereNotReached() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 3, weight: 60, reps: 10)
        let plan = env.store.plan(for: Ex.squat)
        env.store.updatePlanSet(exerciseID: Ex.squat, setID: plan[1].id, weight: 80)
        env.store.updatePlanSet(exerciseID: Ex.squat, setID: plan[2].id, weight: 100)
        env.store.startSession(workoutID: workout.id)
        try edit(env.store, 0, 0, weight: 65)
        env.store.complete(1, clock: env.clock)
        env.store.swapSessionExercise(try XCTUnwrap(env.store.activeSession?.exercises[0].id), to: Ex.legPress)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat).map(\.weight), [65, 80, 100])
    }

    func testANeverDoneAnalogRemembersEverySetThatWasDone() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.store.setPlan(Ex.bench, count: 5, weight: 50, reps: 10)
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        env.store.swapSessionExercise(try XCTUnwrap(env.store.activeSession?.exercises[0].id), to: Ex.legPress)
        for (index, weight) in [100.0, 110, 120, 130].enumerated() { try edit(env.store, 1, index, weight: weight) }
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress).map(\.weight), [100, 110, 120, 130])
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(5, 50, 10))
    }

    func testASkippedWarmUpKeepsItsPlaceInThePlan() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 3, weight: 60, reps: 8)
        let plan = env.store.plan(for: Ex.squat)
        env.store.updatePlanSet(exerciseID: Ex.squat, setID: plan[1].id, weight: 80)
        env.store.updatePlanSet(exerciseID: Ex.squat, setID: plan[2].id, weight: 100)
        env.store.startSession(workoutID: workout.id)
        let exercise = try XCTUnwrap(env.store.activeSession?.exercises[0])
        env.store.removeSessionSet(exerciseID: exercise.id, setID: exercise.sets[0].id)
        try edit(env.store, 0, 0, weight: 85)
        env.store.complete(1, clock: env.clock)
        env.store.swapSessionExercise(exercise.id, to: Ex.legPress)
        env.store.finishSession()
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat).map(\.weight), [60, 85, 100])
    }

    // MARK: The same exercise once more

    func testALightFinisherDoesNotReplaceTheMainSets() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.store.setPlan(Ex.bench, count: 3, weight: 50, reps: 10)
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        env.store.addSessionExercises([Ex.bench])
        try edit(env.store, 1, 0, weight: 30, reps: 20)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 50, 10))
    }

    func testAnExerciseAddedBackAfterASwapKeepsItsNumberOfSets() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.store.setPlan(Ex.bench, count: 3, weight: 40, reps: 8)
        env.store.startSession(workoutID: workout.id)
        try edit(env.store, 0, 0, weight: 45)
        env.store.complete(1, clock: env.clock)
        env.store.swapSessionExercise(try XCTUnwrap(env.store.activeSession?.exercises[0].id), to: Ex.legPress)
        env.store.completeAll(clock: env.clock)
        env.store.addSessionExercises([Ex.bench])
        XCTAssertEqual(env.store.activeSession?.specs(at: 2), specs(3, 45, 8))
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 45, 8))
    }

    // MARK: Full disk

    func testAFinishedWorkoutIsNotLostWhenTheDiskIsFull() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        XCTAssertFalse(env.store.saveFailed)

        env.persistence.failsToSave = true
        env.store.finishSession()
        XCTAssertTrue(env.store.saveFailed)
        XCTAssertEqual(env.reloaded().activeSession?.doneSets, 3, "The disk still has the running workout")

        env.persistence.failsToSave = false
        env.store.retrySaving()
        XCTAssertFalse(env.store.saveFailed)
        XCTAssertEqual(env.reloaded().history.count, 1)
        XCTAssertNil(env.reloaded().activeSession)
    }

    // MARK: Forgotten workouts

    func testAForgottenWorkoutEndsWithItsLastSet() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(2, clock: env.clock)
        let lastSet = env.clock.now
        env.clock.advance(20 * 3600)
        XCTAssertEqual(env.store.activeSession?.isForgotten(at: env.clock.now), true)

        let summary = env.store.finishSession()

        XCTAssertEqual(env.store.history.first?.finishedAt, lastSet)
        XCTAssertEqual(env.store.workout(workout.id)?.lastPerformedAt, lastSet)
        XCTAssertEqual(summary?.duration, 120)
    }

    func testALongRestIsNotAForgottenWorkout() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        env.clock.advance(50 * 60)
        env.store.finishSession()
        XCTAssertEqual(env.store.history.first?.finishedAt, env.clock.now)
    }

    func testAWatchWorkoutDeliveredLateTakesItsPlaceInTheHistory() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let onWatch = WorkoutSession(
            workoutID: workout.id, title: "Ноги", startedAt: env.clock.now,
            exercises: [SessionExercise(exerciseID: Ex.squat, sets: specs(1, 70, 5).map(SessionSet.init))]
        )
        var queue = WatchQueue()
        queue.append(.start(onWatch), sessionID: onWatch.id)
        queue.append(.mark(onWatch.exercises[0].sets[0].id, done: true, date: env.clock.now.addingTimeInterval(60)), sessionID: onWatch.id)
        queue.append(.finish(env.clock.now.addingTimeInterval(120)), sessionID: onWatch.id)

        env.clock.advance(86_400)
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()
        let onPhone = try XCTUnwrap(env.store.history.first)
        env.store.receive(queue)

        XCTAssertEqual(env.store.history.map(\.id), [onPhone.id, onWatch.id])
        XCTAssertEqual(env.store.workout(workout.id)?.lastPerformedAt, onPhone.finishedAt)
    }

    // MARK: Body values and planks

    func testHealthOnlyReplacesATypedWeightWithANewerMeasurement() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var profile = UserProfile(gender: .male)
        profile.setWeight(85, at: start)
        profile.takeMeasured(weight: .init(value: 78, date: start.addingTimeInterval(-86_400)), height: .init(value: 181, date: start))
        XCTAssertEqual(profile.weightKg, 85)
        XCTAssertEqual(profile.heightCm, 181)
        profile.takeMeasured(weight: .init(value: 84, date: start.addingTimeInterval(86_400)), height: nil)
        XCTAssertEqual(profile.weightKg, 84)
        XCTAssertEqual(try JSONDecoder().decode(UserProfile.self, from: JSONEncoder().encode(profile)), profile)
    }

    func testSecondsOfAPlankAreNotRepetitions() {
        let plank = ExerciseCatalog.byID["plank"]
        XCTAssertEqual(plank?.countLabel(60), "60 сек")
        XCTAssertTrue(ExerciseCatalog.timedIDs.allSatisfy { ExerciseCatalog.byID[$0] != nil })
        let session = finishedSession(start: Date(timeIntervalSince1970: 1_800_000_000), done: [("plank", specs(2, 0, 60)), (Ex.squat, specs(1, 50, 5))])
        let summary = StatsEngine.summary(for: session, history: [], bodyWeightKg: nil, isBodyweight: { _ in false }, now: Date())
        XCTAssertEqual(summary.totalReps, 5)
    }
}
