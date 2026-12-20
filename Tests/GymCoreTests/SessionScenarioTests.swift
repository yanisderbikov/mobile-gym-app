import XCTest
@testable import GymCore

/// Whole evenings in the gym: longer sequences of taps, and the awkward corners between the single actions.
final class SessionScenarioTests: XCTestCase {
    private func decodeSession(_ json: String) throws -> WorkoutSession {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(WorkoutSession.self, from: Data(json.utf8))
    }

    /// A session saved without a cursor: squat (1 of 2 done), leg press, Romanian deadlift (both untouched).
    private let noCursorJSON = """
    {
      "id": "11111111-1111-1111-1111-111111111111",
      "startedAt": 1800000000000,
      "exercises": [
        {
          "id": "22222222-2222-2222-2222-222222222222",
          "exerciseID": "squat-barbell",
          "sets": [
            {"id": "AAAAAAAA-0000-0000-0000-000000000001", "weight": 100, "reps": 5, "doneOrder": 0, "completedAt": 1800000060000},
            {"id": "AAAAAAAA-0000-0000-0000-000000000002", "weight": 100, "reps": 5},
            {"id": "AAAAAAAA-0000-0000-0000-000000000003", "weight": 100, "reps": 5}
          ]
        },
        {
          "id": "33333333-3333-3333-3333-333333333333",
          "exerciseID": "leg-press",
          "sets": [
            {"id": "AAAAAAAA-0000-0000-0000-000000000004", "weight": 140, "reps": 12},
            {"id": "AAAAAAAA-0000-0000-0000-000000000005", "weight": 140, "reps": 12}
          ]
        },
        {
          "id": "44444444-4444-4444-4444-444444444444",
          "exerciseID": "romanian-deadlift",
          "sets": [
            {"id": "AAAAAAAA-0000-0000-0000-000000000006", "weight": 60, "reps": 10}
          ]
        }
      ]
    }
    """

    // MARK: - A busy gym

    func testBusyGymEvening() {
        // Sketch: "Тренировка ног". The rack is taken, so the squat is postponed.
        var session = makeSession([
            (Ex.squat, specs(3, 100, 5)),
            (Ex.legPress, specs(2, 140, 12)),
            (Ex.rdl, specs(3, 60, 10)),
            (Ex.bench, specs(1, 60, 8)),
        ])
        let squat = session.exercises[0]
        let legPress = session.exercises[1]
        let rdl = session.exercises[2]

        XCTAssertTrue(session.makeCurrent(legPress.id))
        XCTAssertEqual((0..<4).map { session.progress(ofExerciseAt: $0) }, [.upcoming, .current, .upcoming, .upcoming])

        // Leg press: the first set felt light, so the weight goes up for both sets.
        session.updateSet(exerciseID: legPress.id, setID: legPress.sets[0].id, weight: 150)
        session.complete(2)
        XCTAssertEqual(session.specs(at: 1), specs(2, 150, 12))
        XCTAssertEqual(session.currentExercise?.id, rdl.id, "After the leg press comes the next card, not the postponed squat")

        // Romanian deadlift: one set done, then the bar is needed by someone else: the rest goes to an analog.
        session.complete(1)
        XCTAssertTrue(session.swapExercise(rdl.id, to: Ex.latPulldown, plannedSets: [spec(45, 12)]))
        XCTAssertEqual(session.exerciseIDs, [Ex.squat, Ex.legPress, Ex.rdl, Ex.latPulldown, Ex.bench])
        XCTAssertEqual(session.specs(at: 3), specs(2, 45, 12), "Two sets were left; the one planned set is repeated")
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 3, setIndex: 0))
        XCTAssertEqual((0..<5).map { session.progress(ofExerciseAt: $0) }, [.upcoming, .done, .done, .current, .upcoming])

        // One more set than planned on the analog, then a mistaken tap and "<".
        session.complete(2)
        XCTAssertEqual(session.currentExercise?.exerciseID, Ex.bench)
        XCTAssertTrue(session.addSet(toExercise: session.exercises[3].id))
        XCTAssertEqual(session.currentExercise?.exerciseID, Ex.bench, "Adding a set to a finished card does not pull the user back")
        session.complete(1)   // bench
        XCTAssertEqual(session.currentExercise?.id, squat.id, "After the last card the flow wraps to the postponed squat")
        session.complete(1)   // squat set 1 by mistake
        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertTrue(session.undoLastSet(), "One more '<' goes back to the bench press")
        XCTAssertEqual(session.currentExercise?.exerciseID, Ex.bench)
        session.complete(1)   // bench again
        XCTAssertEqual(session.currentExercise?.id, squat.id)

        // Squat at last, then the extra lat pulldown set that was added on the way.
        session.complete(3)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 3, setIndex: 2))
        XCTAssertFalse(session.isAllDone)
        session.complete(1)

        XCTAssertTrue(session.isAllDone)
        XCTAssertEqual(session.totalSets, 3 + 2 + 1 + 3 + 1)
        XCTAssertEqual(session.doneSets, session.totalSets)
        XCTAssertEqual(session.exercises.map(\.updatesPlan), [true, true, false, false, true])
        XCTAssertEqual((0..<5).map { session.progress(ofExerciseAt: $0) }, [.done, .done, .done, .done, .done])
        let orders = session.exercises.flatMap(\.sets).compactMap(\.doneOrder)
        XCTAssertEqual(Set(orders).count, orders.count)
    }

    func testEditCompleteUndoEditAgain() {
        // The bottom panel: tap the box, type, ">" - then "<" and correct the numbers.
        var session = makeSession([(Ex.squat, specs(3, 100, 5))])
        let squat = session.exercises[0]

        session.updateSet(exerciseID: squat.id, setID: squat.sets[0].id, weight: 105, reps: 4)
        XCTAssertEqual(session.specs(at: 0), specs(3, 105, 4), "Straight sets follow the first edit")
        session.complete(1)
        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentSet?.spec, spec(105, 4), "The returned set shows what was entered")

        session.updateSet(exerciseID: squat.id, setID: squat.sets[0].id, weight: 102.5)
        XCTAssertEqual(session.specs(at: 0), specs(3, 102.5, 4), "After '<' the set is not done, so the later sets follow again")
        session.complete(1)

        // Correcting the completed set afterwards touches only that set.
        session.updateSet(exerciseID: squat.id, setID: squat.sets[0].id, reps: 3)
        XCTAssertEqual(session.specs(at: 0), [spec(102.5, 3), spec(102.5, 4), spec(102.5, 4)])
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
    }

    func testLastCompletionDateFollowsUndo() {
        var session = makeSession([(Ex.squat, specs(3, 100, 5))])
        let t1 = sessionStart.addingTimeInterval(60)
        let t2 = sessionStart.addingTimeInterval(200)
        session.completeCurrentSet(at: t1)
        session.completeCurrentSet(at: t2)
        XCTAssertEqual(session.lastCompletionDate, t2)

        session.undoLastSet()
        XCTAssertEqual(session.lastCompletionDate, t1, "The rest timer goes back to the previous set")

        session.undoLastSet()
        XCTAssertNil(session.lastCompletionDate)
    }

    func testEverythingDoneThenAddingAtTheLimitStaysDone() {
        var session = makeSession([(Ex.squat, specs(Limits.maxSetsPerExercise, 100, 5))])
        session.complete(Limits.maxSetsPerExercise)
        XCTAssertTrue(session.isAllDone)
        let snapshot = session

        XCTAssertFalse(session.addSet(toExercise: session.exercises[0].id))

        XCTAssertEqual(session, snapshot)
        XCTAssertNil(session.currentPosition)
    }

    func testRemovingADoneSetOfAFinishedExerciseKeepsTheCurrentOne() {
        var session = makeLegSession(sets: 2)
        let squat = session.exercises[0]
        session.complete(3)   // squat ×2, leg press ×1

        XCTAssertTrue(session.removeSet(squat.sets[0].id, fromExercise: squat.id))

        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 1))
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .done)
        XCTAssertEqual(session.doneSets, 2)
        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0), "Undo still follows the completion order")
        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentSet?.id, squat.sets[1].id)
    }

    // MARK: - Swap corners

    func testProgressOfTheTwoHalvesAfterASplit() {
        var session = makeSession([(Ex.squat, specs(3, 100, 5)), (Ex.rdl, specs(1, 60, 10))])
        session.complete(1)
        session.swapExercise(session.exercises[0].id, to: Ex.legPress, plannedSets: [])

        XCTAssertEqual(session.progress(ofExerciseAt: 0), .done, "What was done of the squat is a finished card")
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .current)
        XCTAssertEqual(session.progress(ofExerciseAt: 2), .upcoming)

        session.complete(2)
        XCTAssertEqual((0..<3).map { session.progress(ofExerciseAt: $0) }, [.done, .done, .current])
    }

    func testOriginalHalfUndoneCompletelyAndSwappedKeepsItsNumberOfSets() {
        var session = makeSession([(Ex.squat, specs(4, 100, 5))])
        let squat = session.exercises[0]
        session.complete(2)
        session.swapExercise(squat.id, to: Ex.legPress, plannedSets: [])
        session.undoLastSet()
        session.undoLastSet()
        XCTAssertEqual(session.doneMap, [[false, false], [false, false]])
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))

        // The squat half is untouched again; replacing it must not bring a whole five-set plan into the session.
        XCTAssertTrue(session.swapExercise(squat.id, to: Ex.rdl, plannedSets: specs(5, 60, 10)))

        XCTAssertEqual(session.exerciseIDs, [Ex.rdl, Ex.legPress])
        XCTAssertEqual(session.exercises[0].id, squat.id)
        XCTAssertEqual(session.specs(at: 0), specs(2, 60, 10))
        XCTAssertEqual(session.exercises[0].replacedExerciseID, Ex.squat)
        XCTAssertEqual(session.exercises.map(\.updatesPlan), [false, false])
        XCTAssertEqual(session.totalSets, 4, "Still the four sets the exercise started with")
    }

    func testSplitHalfSwappedWithAShorterPlanRepeatsItsLastSet() {
        var session = makeSession([(Ex.squat, specs(5, 100, 5))])
        session.complete(1)
        session.swapExercise(session.exercises[0].id, to: Ex.legPress, plannedSets: [])
        let half = session.exercises[1]
        XCTAssertEqual(half.sets.count, 4)

        XCTAssertTrue(session.swapExercise(half.id, to: Ex.rdl, plannedSets: [spec(60, 10), spec(70, 8)]))

        XCTAssertEqual(session.specs(at: 1), [spec(60, 10), spec(70, 8), spec(70, 8), spec(70, 8)])
    }

    func testSwapToAnExerciseThatIsAlreadyInTheSessionKeepsBothCards() {
        // The engine does not forbid it: the same exercise can be on two cards (the summary merges them).
        var session = makeLegSession(sets: 2)
        let squat = session.exercises[0]

        XCTAssertTrue(session.swapExercise(squat.id, to: Ex.legPress, plannedSets: specs(2, 140, 12)))

        XCTAssertEqual(session.exerciseIDs, [Ex.legPress, Ex.legPress, Ex.rdl])
        XCTAssertEqual(Set(session.exercises.map(\.id)).count, 3)
        XCTAssertEqual(Set(session.exercises.flatMap(\.sets).map(\.id)).count, 6)
        session.complete(6)
        XCTAssertTrue(session.isAllDone)
    }

    func testSwapNeverChangesWhichExerciseIsCurrentUnlessItIsTheSwappedOne() {
        var session = makeLegSession(sets: 2)
        session.complete(1)
        let rdl = session.exercises[2]
        session.makeCurrent(rdl.id)
        session.complete(1)

        // In place (leg press is untouched) and split (squat is half done): the user stays on the deadlift.
        XCTAssertTrue(session.swapExercise(session.exercises[1].id, to: Ex.bench, plannedSets: specs(3, 60, 8)))
        XCTAssertEqual(session.currentExercise?.id, rdl.id)
        XCTAssertTrue(session.swapExercise(session.exercises[0].id, to: Ex.latPulldown, plannedSets: []))
        XCTAssertEqual(session.currentExercise?.id, rdl.id)
        XCTAssertEqual(session.cursorExerciseID, rdl.id)
        XCTAssertEqual(session.currentSet?.id, rdl.sets[1].id)
    }

    // MARK: - A session saved without a cursor

    func testRemovingASetWithoutASavedCursorKeepsTheCurrentExercise() throws {
        var session = try decodeSession(noCursorJSON)
        XCTAssertNil(session.cursorExerciseID)
        let squat = session.exercises[0]
        XCTAssertEqual(session.currentExercise?.id, squat.id)

        // Squat still has one undone set after this: it must stay current instead of jumping to the leg press.
        XCTAssertTrue(session.removeSet(squat.sets[2].id, fromExercise: squat.id))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))

        // A set of another exercise does not matter either.
        let legPress = session.exercises[1]
        XCTAssertTrue(session.removeSet(legPress.sets[0].id, fromExercise: legPress.id))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))

        // The last undone squat set goes away: now the flow moves on.
        XCTAssertTrue(session.removeSet(squat.sets[1].id, fromExercise: squat.id))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
        XCTAssertEqual(session.cursorExerciseID, legPress.id)
    }

    func testRemovingTheCurrentExerciseWithoutASavedCursorContinuesBelow() throws {
        var session = try decodeSession(noCursorJSON)
        // Make the middle exercise the effective current one by finishing the squat.
        session.complete(2)
        var saved = session
        saved.cursorExerciseID = nil
        XCTAssertEqual(saved.currentExercise?.exerciseID, Ex.legPress)

        XCTAssertTrue(saved.removeExercise(saved.exercises[1].id))

        XCTAssertEqual(saved.exerciseIDs, [Ex.squat, Ex.rdl])
        XCTAssertEqual(saved.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
        XCTAssertEqual(saved.cursorExerciseID, saved.exercises[1].id)
    }

    func testRemovingAnotherExerciseWithoutASavedCursorKeepsTheCurrentOne() throws {
        var session = try decodeSession(noCursorJSON)
        let squat = session.exercises[0]

        XCTAssertTrue(session.removeExercise(session.exercises[2].id))

        XCTAssertEqual(session.currentExercise?.id, squat.id)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
    }

    func testAStaleCursorFallsBackToTheFirstUnfinishedExercise() {
        var session = makeLegSession(sets: 1)
        session.complete(1)
        // A cursor that points at a finished or unknown exercise (damaged file) must not block the workout.
        session.cursorExerciseID = session.exercises[0].id
        XCTAssertEqual(session.currentExerciseIndex, 1)
        session.cursorExerciseID = UUID()
        XCTAssertEqual(session.currentExerciseIndex, 1)
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .current)

        XCTAssertTrue(session.completeCurrentSet(at: sessionStart))
        XCTAssertEqual(session.currentExerciseIndex, 2)
        XCTAssertEqual(session.cursorExerciseID, session.exercises[2].id)
    }
}
