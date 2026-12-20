import XCTest
@testable import GymCore

/// Editing weight/reps and adding/removing sets while the workout is running.
final class SessionEditingTests: XCTestCase {
    private func oneExercise(_ sets: [SetSpec]) -> WorkoutSession {
        makeSession([(Ex.squat, sets)])
    }

    private func update(
        _ session: inout WorkoutSession,
        exercise e: Int = 0,
        set s: Int,
        weight: Double? = nil,
        reps: Int? = nil,
        propagate: Bool = true
    ) {
        let exercise = session.exercises[e]
        session.updateSet(exerciseID: exercise.id, setID: exercise.sets[s].id, weight: weight, reps: reps, propagate: propagate)
    }

    // MARK: - updateSet: propagation

    func testEditingAnUndoneSetCarriesStraightSetsAlong() {
        var session = oneExercise(specs(3, 50, 10))
        update(&session, set: 0, weight: 60)
        XCTAssertEqual(session.specs(at: 0), specs(3, 60, 10))
    }

    func testPropagationSkipsSetsThatHadADifferentValue() {
        var session = oneExercise([spec(50, 10), spec(55, 10), spec(50, 10)])
        update(&session, set: 0, weight: 60)
        XCTAssertEqual(session.specs(at: 0), [spec(60, 10), spec(55, 10), spec(60, 10)])
    }

    func testPropagationOnlyGoesForward() {
        var session = oneExercise(specs(3, 50, 10))
        update(&session, set: 1, weight: 60)
        XCTAssertEqual(session.specs(at: 0), [spec(50, 10), spec(60, 10), spec(60, 10)])
    }

    func testEditingTheLastSetChangesOnlyIt() {
        var session = oneExercise(specs(3, 50, 10))
        update(&session, set: 2, weight: 70, reps: 6)
        XCTAssertEqual(session.specs(at: 0), [spec(50, 10), spec(50, 10), spec(70, 6)])
    }

    func testWeightAndRepsPropagateIndependently() {
        var session = oneExercise([spec(50, 10), spec(50, 8), spec(60, 10), spec(50, 10)])
        update(&session, set: 0, weight: 55, reps: 12)
        XCTAssertEqual(session.specs(at: 0), [spec(55, 12), spec(55, 8), spec(60, 12), spec(55, 12)])
    }

    func testWeightOnlyEditKeepsReps() {
        var session = oneExercise([spec(50, 10), spec(50, 8)])
        update(&session, set: 0, weight: 52.5)
        XCTAssertEqual(session.specs(at: 0), [spec(52.5, 10), spec(52.5, 8)])
    }

    func testRepsOnlyEditKeepsWeight() {
        var session = oneExercise([spec(50, 10), spec(60, 10)])
        update(&session, set: 0, reps: 12)
        XCTAssertEqual(session.specs(at: 0), [spec(50, 12), spec(60, 12)])
    }

    func testDoneSetsNeverFollowAnEdit() {
        var session = oneExercise(specs(4, 50, 10))
        session.complete(2)
        update(&session, set: 2, weight: 60, reps: 8)
        XCTAssertEqual(session.specs(at: 0), [spec(50, 10), spec(50, 10), spec(60, 8), spec(60, 8)])
    }

    func testEditingADoneSetDoesNotPropagate() {
        var session = oneExercise(specs(3, 50, 10))
        session.complete(1)
        update(&session, set: 0, weight: 70, reps: 6)
        XCTAssertEqual(session.specs(at: 0), [spec(70, 6), spec(50, 10), spec(50, 10)])
        XCTAssertTrue(session.exercises[0].sets[0].isDone, "Correcting a completed set keeps it completed")
    }

    func testEditingADoneSetDoesNotTouchOtherDoneSets() {
        var session = oneExercise(specs(3, 50, 10))
        session.complete(3)
        update(&session, set: 0, weight: 70)
        XCTAssertEqual(session.specs(at: 0), [spec(70, 10), spec(50, 10), spec(50, 10)])
        XCTAssertTrue(session.isAllDone)
    }

    func testPropagateFalseChangesOnlyTheEditedSet() {
        var session = oneExercise(specs(3, 50, 10))
        update(&session, set: 0, weight: 60, reps: 8, propagate: false)
        XCTAssertEqual(session.specs(at: 0), [spec(60, 8), spec(50, 10), spec(50, 10)])
    }

    func testEditStaysInsideTheExercise() {
        var session = makeSession([(Ex.squat, specs(2, 50, 10)), (Ex.legPress, specs(2, 50, 10))])
        update(&session, exercise: 0, set: 0, weight: 80)
        XCTAssertEqual(session.specs(at: 0), specs(2, 80, 10))
        XCTAssertEqual(session.specs(at: 1), specs(2, 50, 10), "Other exercises with the same numbers are not touched")
    }

    func testEditKeepsDoneStateOrderAndCursor() {
        var session = makeLegSession(sets: 2)
        session.complete(1)
        let before = session
        update(&session, set: 1, weight: 110)

        XCTAssertEqual(session.doneMap, before.doneMap)
        XCTAssertEqual(session.cursorExerciseID, before.cursorExerciseID)
        XCTAssertEqual(session.completionCounter, before.completionCounter)
        XCTAssertEqual(session.exercises.flatMap(\.sets).map(\.id), before.exercises.flatMap(\.sets).map(\.id))
        XCTAssertEqual(session.currentSet?.spec, spec(110, 5))
    }

    func testRepeatedEditsKeepFollowingTheChain() {
        // 50 → 60 → 62.5: sets that followed the first edit keep following the next ones.
        var session = oneExercise(specs(3, 50, 10))
        update(&session, set: 0, weight: 60)
        update(&session, set: 0, weight: 62.5)
        XCTAssertEqual(session.specs(at: 0), specs(3, 62.5, 10))
    }

    func testEditWithTheSameValueChangesNothing() {
        var session = oneExercise([spec(50, 10), spec(60, 10)])
        let snapshot = session
        update(&session, set: 0, weight: 50, reps: 10)
        XCTAssertEqual(session, snapshot)
    }

    func testEditWithoutValuesChangesNothing() {
        var session = oneExercise(specs(2, 50, 10))
        let snapshot = session
        update(&session, set: 0)
        XCTAssertEqual(session, snapshot)
    }

    func testEditOfUnknownIDsIsIgnored() {
        var session = makeLegSession()
        let snapshot = session
        session.updateSet(exerciseID: UUID(), setID: session.exercises[0].sets[0].id, weight: 1)
        session.updateSet(exerciseID: session.exercises[0].id, setID: UUID(), weight: 1)
        // A set id that belongs to another exercise must not be found either.
        session.updateSet(exerciseID: session.exercises[0].id, setID: session.exercises[1].sets[0].id, weight: 1)
        XCTAssertEqual(session, snapshot)
    }

    // MARK: - updateSet: clamping

    func testWeightIsClamped() {
        var session = oneExercise(specs(1, 50, 10))

        update(&session, set: 0, weight: -5)
        XCTAssertEqual(session.specs(at: 0).first?.weight, 0)

        update(&session, set: 0, weight: 5_000)
        XCTAssertEqual(session.specs(at: 0).first?.weight, Limits.maxWeight)

        update(&session, set: 0, weight: 32.567)
        XCTAssertEqual(session.specs(at: 0).first?.weight, 32.57)

        update(&session, set: 0, weight: .nan)
        XCTAssertEqual(session.specs(at: 0).first?.weight, 0)

        update(&session, set: 0, weight: .infinity)
        XCTAssertEqual(session.specs(at: 0).first?.weight, 0)
    }

    func testRepsAreClamped() {
        var session = oneExercise(specs(1, 50, 10))

        update(&session, set: 0, reps: 0)
        XCTAssertEqual(session.specs(at: 0).first?.reps, 1)

        update(&session, set: 0, reps: -3)
        XCTAssertEqual(session.specs(at: 0).first?.reps, 1)

        update(&session, set: 0, reps: 5_000)
        XCTAssertEqual(session.specs(at: 0).first?.reps, Limits.maxReps)
    }

    func testTheClampedValueIsWhatPropagates() {
        var session = oneExercise(specs(3, 50, 10))
        update(&session, set: 0, weight: 5_000, reps: 0)
        XCTAssertEqual(session.specs(at: 0), specs(3, Limits.maxWeight, 1))
    }

    func testLimitsHelpers() {
        XCTAssertEqual(Limits.clampWeight(0), 0)
        XCTAssertEqual(Limits.clampWeight(32.5), 32.5)
        XCTAssertEqual(Limits.clampWeight(1.25), 1.25)
        XCTAssertEqual(Limits.clampWeight(999.5), 999.5)
        XCTAssertEqual(Limits.clampWeight(999.6), 999.5)
        XCTAssertEqual(Limits.clampWeight(-0.01), 0)
        XCTAssertEqual(Limits.clampWeight(-.infinity), 0)
        XCTAssertEqual(Limits.clampWeight(.nan), 0)
        XCTAssertEqual(Limits.clampReps(1), 1)
        XCTAssertEqual(Limits.clampReps(0), 1)
        XCTAssertEqual(Limits.clampReps(Int.min), 1)
        XCTAssertEqual(Limits.clampReps(999), 999)
        XCTAssertEqual(Limits.clampReps(Int.max), 999)
    }

    // MARK: - addSet

    func testAddSetAppendsAnUndoneCopyOfTheLastSet() {
        var session = oneExercise([spec(50, 10), spec(60, 8)])
        let exercise = session.exercises[0]

        XCTAssertTrue(session.addSet(toExercise: exercise.id))

        XCTAssertEqual(session.specs(at: 0), [spec(50, 10), spec(60, 8), spec(60, 8)])
        XCTAssertEqual(session.exercises[0].sets.prefix(2).map(\.id), exercise.sets.map(\.id), "Existing sets keep their identity")
        XCTAssertFalse(exercise.sets.map(\.id).contains(session.exercises[0].sets[2].id))
        XCTAssertEqual(Set(session.exercises[0].sets.map(\.id)).count, 3)
    }

    func testAddedCopyOfADoneSetIsNotDone() {
        var session = oneExercise(specs(1, 50, 10))
        session.complete(1)

        XCTAssertTrue(session.addSet(toExercise: session.exercises[0].id))

        let added = session.exercises[0].sets[1]
        XCTAssertEqual(added.spec, spec(50, 10))
        XCTAssertFalse(added.isDone)
        XCTAssertNil(added.completedAt)
        XCTAssertNil(added.doneOrder)
    }

    func testAddSetRespectsTheLimit() {
        var session = oneExercise(specs(Limits.maxSetsPerExercise - 1, 50, 10))
        let id = session.exercises[0].id

        XCTAssertTrue(session.addSet(toExercise: id))
        XCTAssertEqual(session.exercises[0].sets.count, Limits.maxSetsPerExercise)

        let snapshot = session
        XCTAssertFalse(session.addSet(toExercise: id))
        XCTAssertEqual(session, snapshot)
    }

    func testAddSetToUnknownExerciseFails() {
        var session = makeLegSession()
        let snapshot = session
        XCTAssertFalse(session.addSet(toExercise: UUID()))
        XCTAssertEqual(session, snapshot)
    }

    func testAddSetRevivesAnAllDoneSession() {
        var session = makeSession([(Ex.squat, specs(1, 100, 5)), (Ex.legPress, specs(1, 140, 12))])
        session.complete(2)
        XCTAssertTrue(session.isAllDone)

        XCTAssertTrue(session.addSet(toExercise: session.exercises[0].id))

        XCTAssertFalse(session.isAllDone)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.cursorExerciseID, session.exercises[0].id)
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .current)
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .done)

        session.complete(1)
        XCTAssertTrue(session.isAllDone)
        XCTAssertEqual(session.lastCompletedPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
    }

    func testAddSetToAnotherExerciseKeepsTheCurrentOne() {
        var session = makeLegSession(sets: 2)
        session.complete(1)

        XCTAssertTrue(session.addSet(toExercise: session.exercises[2].id))

        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.exercises[2].sets.count, 3)
    }

    func testAddSetToAFinishedExerciseReopensItWithoutStealingTheCursor() {
        var session = makeLegSession(sets: 1)
        session.complete(1) // squat done, on leg press

        XCTAssertTrue(session.addSet(toExercise: session.exercises[0].id))

        XCTAssertEqual(session.currentExerciseIndex, 1, "The user stays on the exercise he is doing")
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .upcoming, "The reopened exercise is no longer 'done'")

        session.complete(2) // leg press, rdl → wraps to the reopened squat
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
    }

    func testAddSetToTheCurrentExerciseKeepsThePosition() {
        var session = makeLegSession(sets: 2)
        session.complete(1)
        XCTAssertTrue(session.addSet(toExercise: session.exercises[0].id))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.exercises[0].sets.count, 3)
    }

    // MARK: - removeSet

    func testRemoveSetNeverRemovesTheLastSet() {
        var session = oneExercise(specs(2, 50, 10))
        let exercise = session.exercises[0]

        XCTAssertTrue(session.removeSet(exercise.sets[0].id, fromExercise: exercise.id))
        XCTAssertEqual(session.exercises[0].sets.map(\.id), [exercise.sets[1].id])

        let snapshot = session
        XCTAssertFalse(session.removeSet(exercise.sets[1].id, fromExercise: exercise.id))
        XCTAssertEqual(session, snapshot)
    }

    func testRemoveSetWithUnknownIDsFails() {
        var session = makeLegSession()
        let snapshot = session
        XCTAssertFalse(session.removeSet(UUID(), fromExercise: session.exercises[0].id))
        XCTAssertFalse(session.removeSet(session.exercises[0].sets[0].id, fromExercise: UUID()))
        XCTAssertFalse(session.removeSet(session.exercises[1].sets[0].id, fromExercise: session.exercises[0].id))
        XCTAssertEqual(session, snapshot)
    }

    func testRemovingTheCurrentSetShowsTheNextOne() {
        var session = oneExercise([spec(50, 10), spec(60, 8), spec(70, 6)])
        let exercise = session.exercises[0]
        session.complete(1)

        XCTAssertTrue(session.removeSet(exercise.sets[1].id, fromExercise: exercise.id))

        XCTAssertEqual(session.currentSet?.id, exercise.sets[2].id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.doneSets, 1)
    }

    func testRemovingTheLastUndoneSetOfTheCurrentExerciseMovesOn() {
        var session = makeLegSession(sets: 2)
        let squat = session.exercises[0]
        session.complete(1)

        XCTAssertTrue(session.removeSet(squat.sets[1].id, fromExercise: squat.id))

        XCTAssertEqual(session.progress(ofExerciseAt: 0), .done)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
        XCTAssertEqual(session.cursorExerciseID, session.exercises[1].id)
    }

    func testRemovingTheLastUndoneSetOfTheLastExerciseWrapsAround() {
        var session = makeLegSession(sets: 2)
        let rdl = session.exercises[2]
        session.makeCurrent(rdl.id)
        session.complete(1)

        XCTAssertTrue(session.removeSet(rdl.sets[1].id, fromExercise: rdl.id))

        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertEqual(session.progress(ofExerciseAt: 2), .done)
    }

    func testRemovingTheVeryLastUndoneSetCompletesTheSession() {
        var session = oneExercise(specs(3, 50, 10))
        let exercise = session.exercises[0]
        session.complete(2)

        XCTAssertTrue(session.removeSet(exercise.sets[2].id, fromExercise: exercise.id))

        XCTAssertTrue(session.isAllDone)
        XCTAssertNil(session.currentPosition)
        XCTAssertNil(session.cursorExerciseID)
        XCTAssertTrue(session.canUndo)
    }

    func testRemovingASetOfAnotherExerciseKeepsTheCursor() {
        var session = makeLegSession(sets: 2)
        session.complete(1)
        let rdl = session.exercises[2]

        XCTAssertTrue(session.removeSet(rdl.sets[0].id, fromExercise: rdl.id))

        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.exercises[2].sets.map(\.id), [rdl.sets[1].id])
    }

    func testRemovingADoneSetKeepsUndoWorking() {
        var session = oneExercise(specs(3, 50, 10))
        let exercise = session.exercises[0]
        session.complete(2)

        XCTAssertTrue(session.removeSet(exercise.sets[1].id, fromExercise: exercise.id))
        XCTAssertEqual(session.doneSets, 1)
        XCTAssertEqual(session.currentSet?.id, exercise.sets[2].id)

        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentSet?.id, exercise.sets[0].id, "Undo now targets the remaining completed set")
        XCTAssertFalse(session.canUndo)
    }

    func testCompletionOrderStaysUniqueAfterRemovingADoneSet() {
        var session = oneExercise(specs(4, 50, 10))
        let exercise = session.exercises[0]
        session.complete(2)
        session.removeSet(exercise.sets[1].id, fromExercise: exercise.id)
        session.complete(2)

        let orders = session.exercises[0].sets.compactMap(\.doneOrder)
        XCTAssertEqual(orders.count, 3)
        XCTAssertEqual(orders, orders.sorted(), "Sets are completed top to bottom")
        XCTAssertEqual(Set(orders).count, orders.count)
        XCTAssertEqual(session.lastCompletedPosition, SetPosition(exerciseIndex: 0, setIndex: 2))
    }

    func testAddThenRemoveRestoresTheExercise() {
        var session = makeLegSession(sets: 2)
        let before = session
        let squat = session.exercises[0]
        session.addSet(toExercise: squat.id)
        let added = session.exercises[0].sets[2].id
        session.removeSet(added, fromExercise: squat.id)
        XCTAssertEqual(session, before)
    }
}
