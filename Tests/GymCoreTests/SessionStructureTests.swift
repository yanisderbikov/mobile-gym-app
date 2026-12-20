import XCTest
@testable import GymCore

/// Swapping an exercise for an analog, removing and adding exercises during a workout.
final class SessionStructureTests: XCTestCase {
    private let legPressPlan = [spec(140, 12), spec(150, 10), spec(160, 8)]

    // MARK: - Swap in place (exercise not started)

    func testSwapOfANotStartedExerciseReplacesItInPlace() {
        var session = makeLegSession(sets: 2)
        let squat = session.exercises[0]

        XCTAssertTrue(session.swapExercise(squat.id, to: Ex.bench, plannedSets: legPressPlan))

        XCTAssertEqual(session.exercises.count, 3)
        let swapped = session.exercises[0]
        XCTAssertEqual(swapped.id, squat.id, "The card keeps its identity and its place")
        XCTAssertEqual(swapped.exerciseID, Ex.bench)
        XCTAssertEqual(swapped.sets.map(\.spec), legPressPlan, "The analog comes with its own remembered sets")
        XCTAssertTrue(swapped.sets.allSatisfy { !$0.isDone })
        XCTAssertTrue(Set(swapped.sets.map(\.id)).isDisjoint(with: squat.sets.map(\.id)))
        XCTAssertEqual(swapped.replacedExerciseID, Ex.squat)
        XCTAssertTrue(swapped.updatesPlan, "A full replacement is remembered like any other exercise")
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertEqual(session.exerciseIDs, [Ex.bench, Ex.legPress, Ex.rdl])
    }

    func testSwapWithoutAPlanKeepsSetCountAndRepsWithZeroWeight() {
        var session = makeSession([(Ex.squat, [spec(100, 5), spec(110, 3), spec(90, 8)])])
        let squat = session.exercises[0]

        XCTAssertTrue(session.swapExercise(squat.id, to: Ex.legPress, plannedSets: []))

        XCTAssertEqual(session.specs(at: 0), [spec(0, 5), spec(0, 3), spec(0, 8)])
        XCTAssertEqual(session.exercises[0].replacedExerciseID, Ex.squat)
    }

    func testSwapOfANonCurrentExerciseKeepsTheCursor() {
        var session = makeLegSession(sets: 2)
        session.complete(1)
        let rdl = session.exercises[2]

        XCTAssertTrue(session.swapExercise(rdl.id, to: Ex.bench, plannedSets: specs(3, 60, 8)))

        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.exercises[2].id, rdl.id)
        XCTAssertEqual(session.exercises[2].exerciseID, Ex.bench)
        XCTAssertEqual(session.exercises[2].sets.count, 3)
        XCTAssertEqual(session.doneSets, 1)
    }

    func testSwapChainRemembersTheOriginalExercise() {
        var session = makeLegSession(sets: 2)
        let id = session.exercises[0].id
        session.swapExercise(id, to: Ex.legPress, plannedSets: [])
        session.swapExercise(id, to: Ex.bench, plannedSets: [])

        XCTAssertEqual(session.exercises[0].exerciseID, Ex.bench)
        XCTAssertEqual(session.exercises[0].replacedExerciseID, Ex.squat)
    }

    func testSwappingBackToTheOriginalClearsTheReplacedMark() {
        var session = makeLegSession(sets: 2)
        let id = session.exercises[0].id
        session.swapExercise(id, to: Ex.bench, plannedSets: [])

        XCTAssertTrue(session.swapExercise(id, to: Ex.squat, plannedSets: specs(2, 100, 5)))

        XCTAssertEqual(session.exercises[0].exerciseID, Ex.squat)
        XCTAssertNil(session.exercises[0].replacedExerciseID, "Squat is not a replacement of itself")
        XCTAssertEqual(session.specs(at: 0), specs(2, 100, 5))
    }

    func testSwapAfterUndoingEverythingIsInPlaceAgain() {
        var session = makeLegSession(sets: 2)
        let squat = session.exercises[0]
        session.complete(1)
        session.undoLastSet()

        XCTAssertTrue(session.swapExercise(squat.id, to: Ex.bench, plannedSets: specs(3, 60, 8)))

        XCTAssertEqual(session.exercises.count, 3)
        XCTAssertEqual(session.exercises[0].id, squat.id)
        XCTAssertEqual(session.exercises[0].sets.count, 3)
        XCTAssertTrue(session.exercises[0].updatesPlan)
    }

    // MARK: - Swap refusals

    func testSwapToTheSameExerciseIsRefused() {
        var session = makeLegSession()
        let snapshot = session
        XCTAssertFalse(session.swapExercise(session.exercises[0].id, to: Ex.squat, plannedSets: specs(5, 1, 1)))
        XCTAssertEqual(session, snapshot)
    }

    func testSwapOfAFullyDoneExerciseIsRefused() {
        var session = makeLegSession(sets: 2)
        session.complete(2)
        let snapshot = session
        XCTAssertFalse(session.swapExercise(session.exercises[0].id, to: Ex.bench, plannedSets: specs(3, 60, 8)))
        XCTAssertEqual(session, snapshot)
    }

    func testSwapOfAnUnknownExerciseIsRefused() {
        var session = makeLegSession()
        let snapshot = session
        XCTAssertFalse(session.swapExercise(UUID(), to: Ex.bench, plannedSets: []))
        XCTAssertEqual(session, snapshot)
    }

    // MARK: - Split (exercise partly done)

    func testSwapOfAPartlyDoneExerciseSplitsIt() {
        var session = makeSession([(Ex.squat, specs(4, 100, 5)), (Ex.rdl, specs(2, 60, 10))])
        let squat = session.exercises[0]
        session.complete(2)

        XCTAssertTrue(session.swapExercise(squat.id, to: Ex.legPress, plannedSets: legPressPlan))

        XCTAssertEqual(session.exerciseIDs, [Ex.squat, Ex.legPress, Ex.rdl], "The analog goes right after the original")

        let original = session.exercises[0]
        XCTAssertEqual(original.id, squat.id)
        XCTAssertEqual(original.sets.map(\.id), Array(squat.sets.prefix(2).map(\.id)), "Completed sets stay with the original")
        XCTAssertTrue(original.isCompleted)
        XCTAssertFalse(original.updatesPlan)
        XCTAssertNil(original.replacedExerciseID)

        let analog = session.exercises[1]
        XCTAssertNotEqual(analog.id, squat.id)
        XCTAssertEqual(analog.sets.map(\.spec), [spec(140, 12), spec(150, 10)], "Only the remaining number of sets moves over")
        XCTAssertTrue(analog.sets.allSatisfy { !$0.isDone })
        XCTAssertFalse(analog.updatesPlan)
        XCTAssertEqual(analog.replacedExerciseID, Ex.squat)

        XCTAssertEqual(session.totalSets, 6)
        XCTAssertEqual(session.doneSets, 2)
        XCTAssertEqual(session.cursorExerciseID, analog.id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
        XCTAssertEqual((0..<3).map { session.progress(ofExerciseAt: $0) }, [.done, .current, .upcoming])
    }

    func testSplitRepeatsTheLastPlannedSetWhenThePlanIsShorter() {
        var session = makeSession([(Ex.squat, specs(5, 100, 5))])
        session.complete(1)

        XCTAssertTrue(session.swapExercise(session.exercises[0].id, to: Ex.legPress, plannedSets: [spec(140, 12), spec(150, 10)]))

        XCTAssertEqual(session.specs(at: 1), [spec(140, 12), spec(150, 10), spec(150, 10), spec(150, 10)])
    }

    func testSplitWithoutAPlanUsesTheRemainingRepsAndZeroWeight() {
        var session = makeSession([(Ex.squat, [spec(100, 5), spec(110, 3), spec(90, 8)])])
        session.complete(1)

        XCTAssertTrue(session.swapExercise(session.exercises[0].id, to: Ex.legPress, plannedSets: []))

        XCTAssertEqual(session.specs(at: 0), [spec(100, 5)])
        XCTAssertEqual(session.specs(at: 1), [spec(0, 3), spec(0, 8)])
    }

    func testSplitOfANonCurrentExerciseKeepsTheCursor() {
        var session = makeLegSession(sets: 3)
        let squat = session.exercises[0]
        session.complete(1)
        let rdl = session.exercises[2]
        session.makeCurrent(rdl.id)

        XCTAssertTrue(session.swapExercise(squat.id, to: Ex.bench, plannedSets: specs(3, 60, 8)))

        XCTAssertEqual(session.exerciseIDs, [Ex.squat, Ex.bench, Ex.legPress, Ex.rdl])
        XCTAssertEqual(session.cursorExerciseID, rdl.id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 3, setIndex: 0))
        XCTAssertEqual(session.exercises[1].sets.count, 2)
    }

    func testFlowContinuesThroughTheAnalogAfterASplit() {
        var session = makeSession([(Ex.squat, specs(3, 100, 5)), (Ex.rdl, specs(1, 60, 10))])
        session.complete(1)
        session.swapExercise(session.exercises[0].id, to: Ex.legPress, plannedSets: legPressPlan)

        session.complete(2)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 2, setIndex: 0))
        session.complete(1)
        XCTAssertTrue(session.isAllDone)
        XCTAssertEqual(session.doneSets, 4)
    }

    func testUndoRightAfterASplitReturnsToTheOriginalExercise() {
        var session = makeSession([(Ex.squat, specs(3, 100, 5)), (Ex.rdl, specs(1, 60, 10))])
        let squat = session.exercises[0]
        session.complete(2)
        session.swapExercise(squat.id, to: Ex.legPress, plannedSets: legPressPlan)

        XCTAssertTrue(session.undoLastSet())

        XCTAssertEqual(session.currentSet?.id, squat.sets[1].id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))

        session.complete(1)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0), "Then on to the analog again")
    }

    func testSwappingTheAnalogHalfAgainKeepsTheRemainingNumberOfSets() {
        var session = makeSession([(Ex.squat, specs(4, 100, 5))])
        session.complete(2)
        session.swapExercise(session.exercises[0].id, to: Ex.legPress, plannedSets: legPressPlan)
        let analog = session.exercises[1]
        XCTAssertEqual(analog.sets.count, 2)

        // The leg press is busy as well: pick another analog for the two sets that are left.
        XCTAssertTrue(session.swapExercise(analog.id, to: Ex.rdl, plannedSets: specs(5, 60, 10)))

        XCTAssertEqual(session.exercises.count, 2)
        XCTAssertEqual(session.exercises[1].id, analog.id)
        XCTAssertEqual(session.exercises[1].exerciseID, Ex.rdl)
        XCTAssertEqual(session.specs(at: 1), specs(2, 60, 10), "Still two sets to go, not the whole plan of the new analog")
        XCTAssertFalse(session.exercises[1].updatesPlan)
        XCTAssertEqual(session.exercises[1].replacedExerciseID, Ex.squat)
        XCTAssertEqual(session.totalSets, 4)
    }

    func testSplitOfAnAlreadySwappedExercise() {
        var session = makeSession([(Ex.squat, specs(3, 100, 5))])
        let id = session.exercises[0].id
        session.swapExercise(id, to: Ex.legPress, plannedSets: legPressPlan)
        session.complete(1)

        XCTAssertTrue(session.swapExercise(id, to: Ex.rdl, plannedSets: []))

        XCTAssertEqual(session.exerciseIDs, [Ex.legPress, Ex.rdl])
        XCTAssertEqual(session.exercises[0].replacedExerciseID, Ex.squat)
        XCTAssertEqual(session.exercises[1].replacedExerciseID, Ex.legPress)
        XCTAssertEqual(session.specs(at: 1), [spec(0, 10), spec(0, 8)])
    }

    // MARK: - removeExercise

    func testRemovingTheCurrentFirstExerciseMovesToTheNext() {
        var session = makeLegSession(sets: 2)
        let legPress = session.exercises[1]

        XCTAssertTrue(session.removeExercise(session.exercises[0].id))

        XCTAssertEqual(session.exerciseIDs, [Ex.legPress, Ex.rdl])
        XCTAssertEqual(session.cursorExerciseID, legPress.id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
    }

    func testRemovingTheCurrentMiddleExerciseMovesToTheOneBelow() {
        var session = makeLegSession(sets: 2)
        session.makeCurrent(session.exercises[1].id)
        let rdl = session.exercises[2]

        XCTAssertTrue(session.removeExercise(session.exercises[1].id))

        XCTAssertEqual(session.cursorExerciseID, rdl.id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
    }

    func testRemovingTheCurrentLastExerciseWrapsToTheFirstUnfinished() {
        var session = makeLegSession(sets: 2)
        session.complete(1)
        session.makeCurrent(session.exercises[2].id)

        XCTAssertTrue(session.removeExercise(session.exercises[2].id))

        XCTAssertEqual(session.exerciseIDs, [Ex.squat, Ex.legPress])
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
    }

    func testRemovingANonCurrentExerciseKeepsTheCursor() {
        var session = makeLegSession(sets: 2)
        session.makeCurrent(session.exercises[1].id)
        session.complete(1)
        let legPress = session.exercises[1]

        XCTAssertTrue(session.removeExercise(session.exercises[0].id))
        XCTAssertEqual(session.cursorExerciseID, legPress.id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))

        XCTAssertTrue(session.removeExercise(session.exercises[1].id))
        XCTAssertEqual(session.cursorExerciseID, legPress.id)
        XCTAssertEqual(session.exerciseIDs, [Ex.legPress])
    }

    func testRemovingTheLastUnfinishedExerciseCompletesTheSession() {
        var session = makeSession([(Ex.squat, specs(1, 100, 5)), (Ex.legPress, specs(2, 140, 12))])
        session.complete(1)

        XCTAssertTrue(session.removeExercise(session.exercises[1].id))

        XCTAssertTrue(session.isAllDone)
        XCTAssertNil(session.cursorExerciseID)
        XCTAssertNil(session.currentPosition)
        XCTAssertEqual(session.doneSets, 1)
    }

    func testRemovingTheOnlyExerciseLeavesAnEmptyInertSession() {
        var session = makeSession([(Ex.squat, specs(2, 100, 5))])
        session.complete(1)

        XCTAssertTrue(session.removeExercise(session.exercises[0].id))

        XCTAssertTrue(session.exercises.isEmpty)
        XCTAssertNil(session.cursorExerciseID)
        XCTAssertNil(session.currentPosition)
        XCTAssertFalse(session.isAllDone)
        XCTAssertFalse(session.canUndo)
        XCTAssertFalse(session.completeCurrentSet(at: sessionStart))
        XCTAssertFalse(session.undoLastSet())
    }

    func testRemovingAnUnknownExerciseFails() {
        var session = makeLegSession()
        let snapshot = session
        XCTAssertFalse(session.removeExercise(UUID()))
        XCTAssertEqual(session, snapshot)
    }

    func testUndoSkipsSetsOfARemovedExercise() {
        var session = makeLegSession(sets: 1)
        let squat = session.exercises[0]
        session.complete(2) // squat, leg press

        XCTAssertTrue(session.removeExercise(session.exercises[1].id))
        XCTAssertTrue(session.undoLastSet())

        XCTAssertEqual(session.currentSet?.id, squat.sets[0].id)
        XCTAssertFalse(session.canUndo)
    }

    // MARK: - appendExercise

    func testAppendAddsTheExerciseAtTheEnd() {
        var session = makeLegSession(sets: 2)
        session.complete(1)

        session.appendExercise(exerciseID: Ex.bench, sets: [spec(60, 8), spec(65, 6)])

        XCTAssertEqual(session.exerciseIDs, [Ex.squat, Ex.legPress, Ex.rdl, Ex.bench])
        let added = session.exercises[3]
        XCTAssertEqual(added.sets.map(\.spec), [spec(60, 8), spec(65, 6)])
        XCTAssertTrue(added.sets.allSatisfy { !$0.isDone })
        XCTAssertTrue(added.updatesPlan)
        XCTAssertNil(added.replacedExerciseID)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1), "The current exercise does not change")
        XCTAssertEqual(session.progress(ofExerciseAt: 3), .upcoming)
    }

    func testAppendWithoutSetsGetsOneFallbackSet() {
        var session = makeLegSession()
        session.appendExercise(exerciseID: Ex.bench, sets: [])
        XCTAssertEqual(session.specs(at: 3), [SetSpec.fallback])
    }

    func testAppendRevivesAnAllDoneSession() {
        var session = makeSession([(Ex.squat, specs(1, 100, 5))])
        session.complete(1)
        XCTAssertTrue(session.isAllDone)

        session.appendExercise(exerciseID: Ex.bench, sets: specs(2, 60, 8))

        XCTAssertFalse(session.isAllDone)
        XCTAssertEqual(session.cursorExerciseID, session.exercises[1].id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .done)
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .current)
    }

    func testAppendToAnEmptySessionMakesItCurrent() {
        var session = makeSession([])
        session.appendExercise(exerciseID: Ex.bench, sets: specs(2, 60, 8))
        session.appendExercise(exerciseID: Ex.squat, sets: specs(2, 100, 5))

        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertEqual(session.cursorExerciseID, session.exercises[0].id)
    }

    func testAppendedExercisesHaveDistinctIdentity() {
        var session = makeSession([(Ex.squat, specs(1, 100, 5))])
        session.complete(1)
        session.appendExercise(exerciseID: Ex.squat, sets: specs(1, 100, 5))
        session.appendExercise(exerciseID: Ex.squat, sets: specs(1, 100, 5))

        XCTAssertEqual(Set(session.exercises.map(\.id)).count, 3)
        XCTAssertEqual(Set(session.exercises.flatMap(\.sets).map(\.id)).count, 3)
    }
}
