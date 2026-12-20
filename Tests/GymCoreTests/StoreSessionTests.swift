import XCTest
@testable import GymCore

/// Running a workout through the store, and THE rule of the app: an exercise comes back with the weight,
/// reps and number of sets it had last time, in whatever workout it shows up.
final class StoreSessionTests: XCTestCase {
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

    // MARK: - Starting

    func testStartSessionCopiesTheWorkoutAndItsPlans() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Тренировка ног", exerciseIDs: [Ex.squat, Ex.pullUp])
        env.store.setPlan(Ex.squat, to: [spec(100, 5), spec(110, 3)])
        env.clock.advance(3_600)

        XCTAssertTrue(env.store.startSession(workoutID: workout.id))

        let session = env.store.activeSession
        XCTAssertEqual(session?.workoutID, workout.id)
        XCTAssertEqual(session?.title, "Тренировка ног")
        XCTAssertEqual(session?.startedAt, env.clock.now)
        XCTAssertNil(session?.finishedAt)
        XCTAssertEqual(session?.exerciseIDs, [Ex.squat, Ex.pullUp])
        XCTAssertEqual(session?.specs(at: 0), [spec(100, 5), spec(110, 3)])
        XCTAssertEqual(session?.specs(at: 1), specs(3, 0, 10))
        XCTAssertEqual(session?.doneSets, 0)
        XCTAssertEqual(session?.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertEqual(session?.exercises.map(\.updatesPlan), [true, true])
        XCTAssertEqual(env.persistence.state?.activeSession, session, "The running workout is saved at once")
    }

    func testStartSessionFailsForAnEmptyOrUnknownWorkout() {
        let env = makeEnv()
        let empty = env.store.createWorkout(name: "Пустая")
        let saves = env.persistence.stateSaveCount

        XCTAssertFalse(env.store.startSession(workoutID: empty.id))
        XCTAssertFalse(env.store.startSession(workoutID: UUID()))

        XCTAssertNil(env.store.activeSession)
        XCTAssertEqual(env.persistence.stateSaveCount, saves)
    }

    func testStartSessionFailsWhileAnotherSessionIsRunning() {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let back = env.store.createWorkout(name: "Спина", exerciseIDs: [Ex.pullUp])
        XCTAssertTrue(env.store.startSession(workoutID: legs.id))
        env.store.complete(1, clock: env.clock)
        let running = env.store.activeSession

        XCTAssertFalse(env.store.startSession(workoutID: back.id))
        XCTAssertFalse(env.store.startSession(workoutID: legs.id))

        XCTAssertEqual(env.store.activeSession, running, "The running workout is not replaced")
    }

    func testSessionActionsWithoutARunningSessionDoNothing() {
        let env = makeEnv()
        env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let state = env.persistence.state
        let saves = env.persistence.stateSaveCount
        var finished = 0
        env.store.onSessionFinished = { _ in finished += 1 }

        env.store.completeCurrentSet()
        env.store.undoLastSet()
        env.store.updateSessionSet(exerciseID: UUID(), setID: UUID(), weight: 50)
        env.store.addSessionSet(exerciseID: UUID())
        env.store.removeSessionSet(exerciseID: UUID(), setID: UUID())
        env.store.swapSessionExercise(UUID(), to: Ex.legPress)
        env.store.makeCurrent(UUID())
        env.store.addSessionExercises([Ex.bench])
        env.store.removeSessionExercise(UUID())
        env.store.discardSession()
        XCTAssertNil(env.store.finishSession())

        XCTAssertNil(env.store.activeSession)
        XCTAssertEqual(env.persistence.state, state)
        XCTAssertEqual(env.persistence.stateSaveCount, saves)
        XCTAssertEqual(env.persistence.historySaveCount, 0)
        XCTAssertEqual(finished, 0)
    }

    func testEveryTapIsSavedImmediately() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.startSession(workoutID: workout.id)

        env.store.complete(1, clock: env.clock)
        XCTAssertEqual(env.persistence.state?.activeSession, env.store.activeSession)
        XCTAssertEqual(env.persistence.state?.activeSession?.doneSets, 1)

        edit(env.store, exercise: 0, set: 1, weight: 77.5, reps: 7)
        XCTAssertEqual(env.persistence.state?.activeSession?.specs(at: 0), [spec(0, 10), spec(77.5, 7), spec(77.5, 7)])

        env.store.undoLastSet()
        XCTAssertEqual(env.persistence.state?.activeSession?.doneSets, 0)

        env.store.makeCurrent(sessionExercise(env.store, 1).id)
        XCTAssertEqual(env.persistence.state?.activeSession?.currentExerciseIndex, 1)

        env.store.addSessionSet(exerciseID: sessionExercise(env.store, 1).id)
        XCTAssertEqual(env.persistence.state?.activeSession?.exercises[1].sets.count, 4)

        let extra = sessionExercise(env.store, 1).sets[3]
        env.store.removeSessionSet(exerciseID: sessionExercise(env.store, 1).id, setID: extra.id)
        XCTAssertEqual(env.persistence.state?.activeSession?.exercises[1].sets.count, 3)

        env.store.removeSessionExercise(sessionExercise(env.store, 0).id)
        XCTAssertEqual(env.persistence.state?.activeSession?.exerciseIDs, [Ex.legPress])
        XCTAssertEqual(env.persistence.state?.activeSession, env.store.activeSession)
    }

    func testActionsThatChangeNothingAreNotSaved() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        let saves = env.persistence.stateSaveCount

        env.store.undoLastSet()                                     // nothing to undo
        env.store.makeCurrent(UUID())                               // unknown exercise
        env.store.removeSessionSet(exerciseID: UUID(), setID: UUID())
        edit(env.store, exercise: 0, set: 0, weight: 0, reps: 10)   // same values

        XCTAssertEqual(env.persistence.stateSaveCount, saves)
    }

    func testCompletionUsesTheInjectedClock() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        let start = env.clock.now

        env.clock.advance(95)
        env.store.completeCurrentSet()

        XCTAssertEqual(env.store.activeSession?.exercises[0].sets[0].completedAt, start.addingTimeInterval(95))
        XCTAssertEqual(env.store.activeSession?.lastCompletionDate, start.addingTimeInterval(95))
        XCTAssertEqual(env.store.activeSession?.duration(now: env.clock.now), 95)
    }

    func testSessionEditsDoNotTouchThePlanOrTheTemplateBeforeFinishing() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        let plans = env.store.plans
        let template = env.store.workouts
        env.store.startSession(workoutID: workout.id)

        edit(env.store, exercise: 0, set: 0, weight: 120, reps: 3)
        env.store.addSessionSet(exerciseID: sessionExercise(env.store, 0).id)
        env.store.complete(2, clock: env.clock)
        env.store.removeSessionExercise(sessionExercise(env.store, 1).id)

        XCTAssertEqual(env.store.plans, plans)
        XCTAssertEqual(env.store.workouts, template)
    }

    func testPlanEditsDuringASessionDoNotChangeTheRunningSession() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        env.store.startSession(workoutID: workout.id)
        let running = env.store.activeSession

        env.store.setPlan(Ex.squat, count: 5, weight: 60, reps: 12)
        env.store.addExercises([Ex.bench], toWorkout: workout.id)

        XCTAssertEqual(env.store.activeSession, running)
    }

    // MARK: - THE CORE RULE

    func testFinishedWorkoutRemembersWeightRepsAndNumberOfSetsForEveryWorkout() {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        let fullBody = env.store.createWorkout(name: "Всё тело", exerciseIDs: [Ex.bench, Ex.squat, Ex.legPress])

        // Day 1: legs. Squat becomes 4 × 100 кг × 8, leg press becomes 2 × 140 кг × 12.
        XCTAssertTrue(env.store.startSession(workoutID: legs.id))
        edit(env.store, exercise: 0, set: 0, weight: 100, reps: 8)
        env.store.addSessionSet(exerciseID: sessionExercise(env.store, 0).id)
        edit(env.store, exercise: 1, set: 0, weight: 140, reps: 12)
        env.store.removeSessionSet(exerciseID: sessionExercise(env.store, 1).id, setID: sessionExercise(env.store, 1).sets[2].id)
        XCTAssertEqual(env.store.activeSession?.totalSets, 6)
        env.store.completeAll(clock: env.clock)
        XCTAssertNotNil(env.store.finishSession())

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 100, 8))
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(2, 140, 12))

        // Day 2: another workout with the same exercises starts with exactly these values.
        env.clock.advance(86_400)
        XCTAssertTrue(env.store.startSession(workoutID: fullBody.id))
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(3, 0, 10), "Bench was never done: default plan")
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(4, 100, 8))
        XCTAssertEqual(env.store.activeSession?.specs(at: 2), specs(2, 140, 12))

        // Only bench is done today, with 60 кг: squat and leg press keep what they had.
        edit(env.store, exercise: 0, set: 0, weight: 60)
        env.store.complete(3, clock: env.clock)
        XCTAssertNotNil(env.store.finishSession())
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 60, 10))
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 100, 8))
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(2, 140, 12))

        // Day 3: back to legs, and after an app relaunch.
        env.clock.advance(86_400)
        let relaunched = env.reloaded()
        XCTAssertTrue(relaunched.startSession(workoutID: legs.id))
        XCTAssertEqual(relaunched.activeSession?.specs(at: 0), specs(4, 100, 8))
        XCTAssertEqual(relaunched.activeSession?.specs(at: 1), specs(2, 140, 12))
    }

    func testThePlanEqualsExactlyWhatWasDoneSetBySet() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)

        // A pyramid, entered set by set while training.
        edit(env.store, exercise: 0, set: 0, weight: 60, reps: 12)
        env.store.complete(1, clock: env.clock)
        edit(env.store, exercise: 0, set: 1, weight: 80, reps: 10)
        env.store.complete(1, clock: env.clock)
        edit(env.store, exercise: 0, set: 2, weight: 100, reps: 6)
        env.store.complete(1, clock: env.clock)
        env.store.addSessionSet(exerciseID: sessionExercise(env.store, 0).id)
        edit(env.store, exercise: 0, set: 3, weight: 102.5, reps: 4)
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()

        let pyramid = [spec(60, 12), spec(80, 10), spec(100, 6), spec(102.5, 4)]
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), pyramid)
        XCTAssertEqual(env.store.history.first?.specs(at: 0), pyramid)

        env.clock.advance(86_400)
        env.store.startSession(workoutID: workout.id)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), pyramid)
    }

    func testCorrectingACompletedSetIsRemembered() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)

        edit(env.store, exercise: 0, set: 2, reps: 3)   // "the last set was only three reps"
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(100, 5), spec(100, 5), spec(100, 3)])
    }

    func testExercisesWithoutCompletedSetsKeepTheirPlan() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress, Ex.rdl])
        env.store.setPlan(Ex.legPress, count: 3, weight: 140, reps: 12)
        env.store.setPlan(Ex.rdl, count: 3, weight: 60, reps: 10)
        env.store.startSession(workoutID: workout.id)

        // Leg press is edited and gets an extra set but is never performed; RDL is not touched at all.
        edit(env.store, exercise: 1, set: 0, weight: 200, reps: 1)
        env.store.addSessionSet(exerciseID: sessionExercise(env.store, 1).id)
        edit(env.store, exercise: 0, set: 0, weight: 90)
        env.store.complete(3, clock: env.clock)
        XCTAssertNotNil(env.store.finishSession())

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 90, 10))
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(3, 140, 12), "Not performed: nothing to remember")
        XCTAssertEqual(env.store.planSpecs(for: Ex.rdl), specs(3, 60, 10))
    }

    func testAnExerciseStartedButNotFinishedKeepsItsPlannedNumberOfSets() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 4, weight: 100, reps: 5)
        env.store.startSession(workoutID: workout.id)

        edit(env.store, exercise: 0, set: 0, weight: 105)
        env.store.complete(2, clock: env.clock)   // had to leave after two of four sets
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 105, 5), "Leaving early does not shrink the plan")
        XCTAssertEqual(env.store.stats(for: Ex.squat).last?.sets, specs(2, 105, 5), "Statistics count only what was done")
    }

    func testUndoneSetsAreNotCountedAsPerformed() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.setPlan(Ex.legPress, count: 3, weight: 140, reps: 12)
        env.store.startSession(workoutID: workout.id)
        env.store.complete(4, clock: env.clock)             // squat ×3, leg press ×1
        edit(env.store, exercise: 1, set: 1, weight: 150)
        env.store.undoLastSet()                             // leg press set taken back

        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(3, 140, 12))
        XCTAssertTrue(env.store.stats(for: Ex.legPress).isEmpty)
        XCTAssertEqual(env.store.history.first?.doneSets, 3)
    }

    func testEachFinishedWorkoutOverwritesThePreviousValues() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        for (day, weight) in [80.0, 82.5, 85.0].enumerated() {
            env.clock.advance(86_400)
            XCTAssertTrue(env.store.startSession(workoutID: workout.id))
            if day > 0 {
                XCTAssertEqual(env.store.activeSession?.specs(at: 0).first?.weight, [80.0, 82.5][day - 1], "Starts from last time")
            }
            edit(env.store, exercise: 0, set: 0, weight: weight)
            env.store.completeAll(clock: env.clock)
            env.store.finishSession()
        }
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 85, 10))
        XCTAssertEqual(env.store.stats(for: Ex.squat).points.map(\.topWeight), [80, 82.5, 85])
    }

    func testFinishStoresFreshPlanSetIdentities() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()

        let plan = env.store.plan(for: Ex.squat)
        XCTAssertEqual(Set(plan.map(\.id)).count, plan.count)
        // The remembered plan stays editable.
        env.store.updatePlanSet(exerciseID: Ex.squat, setID: plan[0].id, weight: 50)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 50, 10))
    }

    // MARK: - Finishing

    func testFinishRecordsTheSessionAndReturnsItsSummary() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.pullUp])
        env.store.setPlan(Ex.squat, count: 2, weight: 100, reps: 5)
        env.store.setPlan(Ex.pullUp, count: 2, weight: 0, reps: 10)
        env.store.startSession(workoutID: workout.id)
        let startedAt = env.clock.now
        let sessionID = try XCTUnwrap(env.store.activeSession?.id)
        env.store.complete(3, clock: env.clock)      // 2 × squat, 1 × pull-up
        env.clock.advance(120)

        let summary = try XCTUnwrap(env.store.finishSession())

        XCTAssertNil(env.store.activeSession)
        XCTAssertEqual(env.store.history.count, 1)
        let recorded = try XCTUnwrap(env.store.history.first)
        XCTAssertEqual(recorded.id, sessionID)
        XCTAssertEqual(recorded.finishedAt, env.clock.now)
        XCTAssertEqual(recorded.startedAt, startedAt)
        XCTAssertTrue(recorded.isFinished)
        XCTAssertNil(recorded.cursorExerciseID)
        XCTAssertEqual(env.store.historySession(sessionID), recorded)
        XCTAssertEqual(env.store.workout(workout.id)?.lastPerformedAt, env.clock.now)

        XCTAssertEqual(summary.id, sessionID)
        XCTAssertEqual(summary.session, recorded)
        XCTAssertEqual(summary.duration, 300)
        XCTAssertEqual(summary.doneSets, 3)
        XCTAssertEqual(summary.totalSets, 4)
        XCTAssertEqual(summary.totalReps, 20)
        XCTAssertEqual(summary.exercisesDone, 2)
        XCTAssertEqual(summary.volumeKg, 2 * 100 * 5 + 80 * 10, "Pull-ups count with the body weight from the profile")
        XCTAssertTrue(summary.records.isEmpty, "Nothing to beat on the first workout")

        XCTAssertEqual(env.persistence.history, env.store.history)
        XCTAssertNil(env.persistence.state?.activeSession)
        XCTAssertEqual(env.persistence.state?.workouts.first?.lastPerformedAt, env.clock.now)
        XCTAssertEqual(env.persistence.state?.plans[Ex.squat]?.map(\.spec), specs(2, 100, 5))
    }

    func testFinishWithZeroCompletedSetsDiscardsAndRecordsNothing() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        var finished = 0
        env.store.onSessionFinished = { _ in finished += 1 }
        env.store.startSession(workoutID: workout.id)
        edit(env.store, exercise: 0, set: 0, weight: 150, reps: 1)
        env.store.addSessionSet(exerciseID: sessionExercise(env.store, 0).id)

        XCTAssertNil(env.store.finishSession())

        XCTAssertNil(env.store.activeSession)
        XCTAssertTrue(env.store.history.isEmpty)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 100, 5))
        XCTAssertNil(env.store.workout(workout.id)?.lastPerformedAt)
        XCTAssertEqual(finished, 0)
        XCTAssertEqual(env.persistence.historySaveCount, 0)
        XCTAssertNil(env.persistence.state?.activeSession)
        XCTAssertTrue(env.store.stats(for: Ex.squat).isEmpty)
        XCTAssertTrue(env.store.startSession(workoutID: workout.id), "A new workout can be started right away")
    }

    func testFinishAfterUndoingEverythingDiscards() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(2, clock: env.clock)
        env.store.undoLastSet()
        env.store.undoLastSet()

        XCTAssertNil(env.store.finishSession())
        XCTAssertTrue(env.store.history.isEmpty)
        XCTAssertNil(env.store.activeSession)
    }

    func testOnSessionFinishedIsCalledExactlyOnceWithTheSavedSession() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        var received: [WorkoutSession] = []
        var historyCountAtCallback = -1
        env.store.onSessionFinished = { [weak store = env.store] session in
            received.append(session)
            historyCountAtCallback = store?.history.count ?? -1
        }
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)

        XCTAssertNotNil(env.store.finishSession())
        XCTAssertNil(env.store.finishSession(), "A second tap on 'finish' does nothing")

        XCTAssertEqual(received.count, 1)
        XCTAssertEqual(received.first, env.store.history.first)
        XCTAssertEqual(received.first?.isFinished, true)
        XCTAssertEqual(historyCountAtCallback, 1, "The callback runs after the session is saved")
        XCTAssertEqual(env.store.history.count, 1)
    }

    func testDiscardSessionRecordsNothing() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        var finished = 0
        env.store.onSessionFinished = { _ in finished += 1 }
        env.store.startSession(workoutID: workout.id)
        edit(env.store, exercise: 0, set: 0, weight: 150)
        env.store.complete(2, clock: env.clock)

        env.store.discardSession()

        XCTAssertNil(env.store.activeSession)
        XCTAssertTrue(env.store.history.isEmpty)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 100, 5))
        XCTAssertNil(env.store.workout(workout.id)?.lastPerformedAt)
        XCTAssertEqual(finished, 0)
        XCTAssertEqual(env.persistence.historySaveCount, 0)
        XCTAssertNil(env.persistence.state?.activeSession)
        XCTAssertNil(env.reloaded().activeSession)
    }

    func testHistoryIsNewestFirst() {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let back = env.store.createWorkout(name: "Спина", exerciseIDs: [Ex.pullUp])
        var ids: [UUID] = []
        for workout in [legs, back, legs] {
            env.clock.advance(86_400)
            env.store.startSession(workoutID: workout.id)
            if let id = env.store.activeSession?.id {
                ids.append(id)
            }
            env.store.complete(1, clock: env.clock)
            env.store.finishSession()
        }

        XCTAssertEqual(env.store.history.map(\.id), ids.reversed())
        XCTAssertEqual(env.store.history.map(\.title), ["Ноги", "Спина", "Ноги"])
        XCTAssertEqual(env.reloaded().history.map(\.id), ids.reversed())
        XCTAssertEqual(env.store.workout(legs.id)?.lastPerformedAt, env.store.history[0].finishedAt)
        XCTAssertEqual(env.store.workout(back.id)?.lastPerformedAt, env.store.history[1].finishedAt)
    }

    func testFinishingAfterTheWorkoutWasDeletedStillRecordsProgress() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        edit(env.store, exercise: 0, set: 0, weight: 70)
        env.store.complete(3, clock: env.clock)
        env.store.deleteWorkout(workout.id)

        XCTAssertNotNil(env.store.finishSession())

        XCTAssertEqual(env.store.history.count, 1)
        XCTAssertEqual(env.store.history.first?.title, "Ноги")
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 70, 10))
        XCTAssertTrue(env.store.workouts.isEmpty)
    }

    func testSessionKeepsTheTitleItStartedWith() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.renameWorkout(workout.id, to: "День ног")
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.history.first?.title, "Ноги")
        XCTAssertEqual(env.store.workout(workout.id)?.name, "День ног")
        XCTAssertNotNil(env.store.workout(workout.id)?.lastPerformedAt)
    }

    func testFinishingAnAllDoneSessionAfterMoreSetsWereAdded() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        XCTAssertEqual(env.store.activeSession?.isAllDone, true)

        env.store.addSessionSet(exerciseID: sessionExercise(env.store, 0).id)
        XCTAssertEqual(env.store.activeSession?.isAllDone, false)
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 0, 10))
        XCTAssertEqual(env.store.history.first?.doneSets, 4)
    }

    // MARK: - Swap to an analog

    func testSwapInPlaceUsesTheAnalogsPlanAndLeavesTheOriginalPlanAlone() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.rdl])
        env.store.setPlan(Ex.squat, count: 4, weight: 80, reps: 8)
        env.store.setPlan(Ex.legPress, count: 3, weight: 140, reps: 12)
        env.store.startSession(workoutID: workout.id)
        let squatID = sessionExercise(env.store, 0).id

        env.store.swapSessionExercise(squatID, to: Ex.legPress)

        XCTAssertEqual(sessionExercise(env.store, 0).id, squatID)
        XCTAssertEqual(sessionExercise(env.store, 0).exerciseID, Ex.legPress)
        XCTAssertEqual(sessionExercise(env.store, 0).replacedExerciseID, Ex.squat)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(3, 140, 12))
        XCTAssertEqual(env.persistence.state?.activeSession, env.store.activeSession)

        edit(env.store, exercise: 0, set: 0, weight: 150)
        env.store.complete(3, clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(3, 150, 12), "The performed analog is remembered")
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 80, 8), "The replaced exercise keeps its plan")
        XCTAssertEqual(env.store.workout(workout.id)?.exerciseIDs, [Ex.squat, Ex.rdl], "A swap during a workout does not change the template")
        XCTAssertTrue(env.store.stats(for: Ex.squat).isEmpty)
        XCTAssertEqual(env.store.stats(for: Ex.legPress).last?.sets, specs(3, 150, 12))

        // Next time the template brings squat back with its own values.
        env.clock.advance(86_400)
        env.store.startSession(workoutID: workout.id)
        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.squat, Ex.rdl])
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(4, 80, 8))
    }

    func testSwapToAnExerciseThatWasNeverDoneInheritsSetCountAndReps() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 4, weight: 80, reps: 8)
        env.store.startSession(workoutID: workout.id)
        XCTAssertFalse(env.store.hasPlan(for: Ex.legPress))

        env.store.swapSessionExercise(sessionExercise(env.store, 0).id, to: Ex.legPress)

        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(4, 0, 8), "Same sets and reps, the weight is still to be entered")

        edit(env.store, exercise: 0, set: 0, weight: 120)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(4, 120, 8))
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 80, 8))
    }

    func testSwapMidExerciseDoesNotCorruptEitherPlan() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.rdl])
        env.store.setPlan(Ex.squat, count: 4, weight: 80, reps: 8)
        env.store.setPlan(Ex.legPress, count: 3, weight: 140, reps: 12)
        env.store.startSession(workoutID: workout.id)
        let squatID = sessionExercise(env.store, 0).id
        env.store.complete(2, clock: env.clock)

        env.store.swapSessionExercise(squatID, to: Ex.legPress)

        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.squat, Ex.legPress, Ex.rdl])
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(2, 80, 8))
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(2, 140, 12), "Two sets were left")
        XCTAssertEqual(env.store.activeSession?.exercises.map(\.updatesPlan), [false, false, true])
        XCTAssertEqual(env.store.activeSession?.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))

        env.store.complete(2, clock: env.clock)   // both leg press sets
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 80, 8), "Two of four squat sets must not become the plan")
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(3, 140, 12), "Two leftover sets must not become the plan")
        XCTAssertEqual(env.store.stats(for: Ex.squat).last?.sets, specs(2, 80, 8))
        XCTAssertEqual(env.store.stats(for: Ex.legPress).last?.sets, specs(2, 140, 12))
        XCTAssertEqual(env.store.history.first?.doneSets, 4)
    }

    func testSwapMidExerciseToANeverDoneAnalogStartsItsPlan() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 4, weight: 80, reps: 8)
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)

        env.store.swapSessionExercise(sessionExercise(env.store, 0).id, to: Ex.legPress)
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(3, 0, 8))
        edit(env.store, exercise: 1, set: 0, weight: 120)
        env.store.complete(3, clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 80, 8))
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(3, 120, 8), "There was nothing to protect: what was done becomes the plan")
    }

    func testSwapRefusalsLeaveTheSessionUntouched() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.rdl])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(3, clock: env.clock)   // squat fully done
        let running = env.store.activeSession
        let saves = env.persistence.stateSaveCount

        env.store.swapSessionExercise(sessionExercise(env.store, 0).id, to: Ex.legPress)   // fully done
        env.store.swapSessionExercise(sessionExercise(env.store, 1).id, to: Ex.rdl)        // same exercise
        env.store.swapSessionExercise(UUID(), to: Ex.legPress)                             // unknown

        XCTAssertEqual(env.store.activeSession, running)
        XCTAssertEqual(env.persistence.stateSaveCount, saves)
    }

    // MARK: - Adding and removing exercises during a workout

    func testAddSessionExercisesDoesNotChangeTheTemplate() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.bench, count: 4, weight: 60, reps: 8)
        env.store.startSession(workoutID: workout.id)
        let template = env.store.workouts
        let plans = env.store.plans

        env.store.addSessionExercises([Ex.bench, Ex.pullUp])

        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.squat, Ex.bench, Ex.pullUp])
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(4, 60, 8), "Comes with its remembered plan")
        XCTAssertEqual(env.store.activeSession?.specs(at: 2), specs(3, 0, 10), "Never done: default plan")
        XCTAssertEqual(env.store.activeSession?.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertEqual(env.store.workouts, template)
        XCTAssertEqual(env.store.plans, plans)
        XCTAssertFalse(env.store.hasPlan(for: Ex.pullUp))
        XCTAssertEqual(env.persistence.state?.activeSession, env.store.activeSession)
        XCTAssertEqual(env.persistence.state?.workouts, template)
    }

    func testAddSessionExercisesSkipsExercisesThatAreStillInProgress() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)

        env.store.addSessionExercises([Ex.squat, Ex.legPress, Ex.bench, Ex.bench])

        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.squat, Ex.legPress, Ex.bench])
    }

    func testAnExerciseAddedDuringTheWorkoutIsRememberedButNotAddedToTheTemplate() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.addSessionExercises([Ex.bench])
        edit(env.store, exercise: 1, set: 0, weight: 62.5, reps: 6)
        env.store.makeCurrent(sessionExercise(env.store, 1).id)
        env.store.complete(3, clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 62.5, 6))
        XCTAssertEqual(env.store.workout(workout.id)?.exerciseIDs, [Ex.squat])
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 0, 10), "Squat was skipped")

        // The remembered values come back when the exercise is added to any workout later.
        let chest = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.clock.advance(86_400)
        env.store.startSession(workoutID: chest.id)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(3, 62.5, 6))
    }

    func testAddSessionExercisesRevivesAFinishedLookingSession() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)

        env.store.addSessionExercises([Ex.bench])

        XCTAssertEqual(env.store.activeSession?.isAllDone, false)
        XCTAssertEqual(env.store.activeSession?.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
    }

    func testRemovingAPerformedExerciseFromTheSessionForgetsItsProgress() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.setPlan(Ex.squat, count: 3, weight: 100, reps: 5)
        env.store.startSession(workoutID: workout.id)
        edit(env.store, exercise: 0, set: 0, weight: 130)
        env.store.complete(4, clock: env.clock)

        env.store.removeSessionExercise(sessionExercise(env.store, 0).id)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 100, 5))
        XCTAssertTrue(env.store.stats(for: Ex.squat).isEmpty)
        XCTAssertEqual(env.store.history.first?.exerciseIDs, [Ex.legPress])
        XCTAssertEqual(env.store.workout(workout.id)?.exerciseIDs, [Ex.squat, Ex.legPress])
    }

    func testRemovingEveryExerciseAndFinishingDiscardsTheSession() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)

        env.store.removeSessionExercise(sessionExercise(env.store, 0).id)
        XCTAssertEqual(env.store.activeSession?.exercises.isEmpty, true)
        env.store.completeCurrentSet()   // nothing to complete, must not crash
        env.store.undoLastSet()

        XCTAssertNil(env.store.finishSession())
        XCTAssertNil(env.store.activeSession)
        XCTAssertTrue(env.store.history.isEmpty)
    }

    // MARK: - History

    func testDeleteHistorySessionRecomputesLastPerformedDate() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let back = env.store.createWorkout(name: "Спина", exerciseIDs: [Ex.pullUp])
        var finishedAt: [Date] = []
        for workout in [legs, back, legs] {
            env.clock.advance(86_400)
            env.store.startSession(workoutID: workout.id)
            env.store.complete(1, clock: env.clock)
            env.store.finishSession()
            finishedAt.append(env.clock.now)
        }
        let newestLegs = try XCTUnwrap(env.store.history.first)
        let olderLegs = try XCTUnwrap(env.store.history.last)
        XCTAssertEqual(env.store.workout(legs.id)?.lastPerformedAt, finishedAt[2])

        env.store.deleteHistorySession(newestLegs.id)

        XCTAssertEqual(env.store.history.count, 2)
        XCTAssertNil(env.store.historySession(newestLegs.id))
        XCTAssertEqual(env.store.workout(legs.id)?.lastPerformedAt, finishedAt[0], "Falls back to the previous time")
        XCTAssertEqual(env.store.workout(back.id)?.lastPerformedAt, finishedAt[1], "Other workouts are not affected")
        XCTAssertEqual(env.persistence.history.map(\.id), env.store.history.map(\.id))
        XCTAssertEqual(env.persistence.state?.workouts.first?.lastPerformedAt, finishedAt[0])

        env.store.deleteHistorySession(olderLegs.id)
        XCTAssertNil(env.store.workout(legs.id)?.lastPerformedAt, "Never performed any more")

        env.store.deleteHistorySession(UUID())
        XCTAssertEqual(env.store.history.count, 1)

        let reloaded = env.reloaded()
        XCTAssertEqual(reloaded.history, env.store.history)
        XCTAssertEqual(reloaded.workouts, env.store.workouts)
    }

    func testDeletingAnOlderSessionKeepsTheNewestDate() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        for _ in 0..<2 {
            env.clock.advance(86_400)
            env.store.startSession(workoutID: legs.id)
            env.store.complete(1, clock: env.clock)
            env.store.finishSession()
        }
        let newest = try XCTUnwrap(env.store.history.first?.finishedAt)

        env.store.deleteHistorySession(try XCTUnwrap(env.store.history.last?.id))

        XCTAssertEqual(env.store.workout(legs.id)?.lastPerformedAt, newest)
    }

    func testDeletingHistoryUpdatesStatisticsButKeepsThePlan() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: legs.id)
        edit(env.store, exercise: 0, set: 0, weight: 90)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()
        XCTAssertEqual(env.store.stats(for: Ex.squat).sessionsCount, 1)
        XCTAssertEqual(env.store.recentExerciseIDs(), [Ex.squat])

        env.store.deleteHistorySession(try XCTUnwrap(env.store.history.first?.id))

        XCTAssertTrue(env.store.stats(for: Ex.squat).isEmpty)
        XCTAssertTrue(env.store.recentExerciseIDs().isEmpty)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 90, 10), "The remembered weight is not lost with the history entry")
    }

    func testDeletingAHistorySessionOfADeletedWorkout() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: legs.id)
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()
        env.store.deleteWorkout(legs.id)

        env.store.deleteHistorySession(try XCTUnwrap(env.store.history.first?.id))

        XCTAssertTrue(env.store.history.isEmpty)
        XCTAssertTrue(env.persistence.history.isEmpty)
    }

    func testSummaryOfAHistorySessionComparesOnlyWithEarlierWorkouts() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        var summaries: [SessionSummary] = []
        for weight in [80.0, 90.0, 85.0] {
            env.clock.advance(86_400)
            env.store.startSession(workoutID: legs.id)
            edit(env.store, exercise: 0, set: 0, weight: weight)
            env.store.completeAll(clock: env.clock)
            summaries.append(try XCTUnwrap(env.store.finishSession()))
        }

        XCTAssertTrue(summaries[0].records.isEmpty, "First time ever: no record")
        XCTAssertEqual(summaries[1].records, [SessionRecord(exerciseID: Ex.squat, kind: .weight, value: 90, previous: 80)])
        XCTAssertTrue(summaries[2].records.isEmpty, "85 does not beat 90")

        // Looking at an old workout later gives the same answer as on the day it was done.
        let second = env.store.history[1]
        XCTAssertEqual(env.store.summary(for: second).records, summaries[1].records)
        XCTAssertEqual(env.store.summary(for: second).duration, second.duration(now: env.clock.now))
        XCTAssertEqual(env.store.summary(for: second).volumeKg, 3 * 90 * 10)
    }
}
