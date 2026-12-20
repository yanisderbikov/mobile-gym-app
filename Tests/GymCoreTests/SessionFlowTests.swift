import XCTest
@testable import GymCore

/// ">" and "<" on the active workout panel, and which exercise is current.
final class SessionFlowTests: XCTestCase {
    // MARK: - Fresh session

    func testFreshSessionStartsOnTheFirstSet() {
        let session = makeSession([(Ex.squat, specs(3, 100, 5)), (Ex.legPress, specs(2, 140, 12))])

        XCTAssertEqual(session.totalSets, 5)
        XCTAssertEqual(session.doneSets, 0)
        XCTAssertFalse(session.isAllDone)
        XCTAssertFalse(session.isFinished)
        XCTAssertFalse(session.canUndo)
        XCTAssertNil(session.lastCompletedPosition)
        XCTAssertNil(session.lastCompletionDate)
        XCTAssertEqual(session.cursorExerciseID, session.exercises[0].id)
        XCTAssertEqual(session.currentExerciseIndex, 0)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertEqual(session.currentExercise?.exerciseID, Ex.squat)
        XCTAssertEqual(session.currentSet?.spec, spec(100, 5))
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .current)
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .upcoming)
    }

    func testSessionWithoutExercisesIsInert() {
        var session = makeSession([])

        XCTAssertEqual(session.totalSets, 0)
        XCTAssertFalse(session.isAllDone, "An empty session is not a completed one")
        XCTAssertNil(session.cursorExerciseID)
        XCTAssertNil(session.currentExerciseIndex)
        XCTAssertNil(session.currentPosition)
        XCTAssertNil(session.currentSet)
        XCTAssertFalse(session.completeCurrentSet(at: sessionStart))
        XCTAssertFalse(session.undoLastSet())
    }

    // MARK: - Linear flow

    func testLinearFlowGoesSetBySetThenExerciseByExercise() {
        var session = makeSession([(Ex.squat, specs(3, 100, 5)), (Ex.legPress, specs(2, 140, 12))])

        XCTAssertTrue(session.completeCurrentSet(at: sessionStart))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.doneSets, 1)
        XCTAssertTrue(session.canUndo)
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .current)

        XCTAssertTrue(session.completeCurrentSet(at: sessionStart))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 2))

        XCTAssertTrue(session.completeCurrentSet(at: sessionStart))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0), "Next exercise after the last set")
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .done)
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .current)
        XCTAssertEqual(session.cursorExerciseID, session.exercises[1].id)
        XCTAssertFalse(session.isAllDone)

        XCTAssertTrue(session.completeCurrentSet(at: sessionStart))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 1))

        XCTAssertTrue(session.completeCurrentSet(at: sessionStart))
        XCTAssertTrue(session.isAllDone)
        XCTAssertEqual(session.doneSets, 5)
        XCTAssertNil(session.currentPosition)
        XCTAssertNil(session.currentExerciseIndex)
        XCTAssertNil(session.currentExercise)
        XCTAssertNil(session.currentSet)
        XCTAssertNil(session.cursorExerciseID)
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .done)
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .done)
        XCTAssertFalse(session.isFinished, "Completing every set does not finish the workout by itself")
    }

    func testCompleteWhenEverythingIsDoneDoesNothing() {
        var session = makeSession([(Ex.squat, specs(1, 100, 5))])
        session.complete(1)
        let snapshot = session

        XCTAssertFalse(session.completeCurrentSet(at: sessionStart.addingTimeInterval(999)))
        XCTAssertEqual(session, snapshot)
    }

    func testCompletionStampsTimeAndMonotonicOrder() {
        var session = makeSession([(Ex.squat, specs(2, 100, 5)), (Ex.legPress, specs(1, 140, 12))])
        let t1 = sessionStart.addingTimeInterval(60)
        let t2 = sessionStart.addingTimeInterval(200)
        let t3 = sessionStart.addingTimeInterval(410)

        session.completeCurrentSet(at: t1)
        session.completeCurrentSet(at: t2)
        session.completeCurrentSet(at: t3)

        XCTAssertEqual(session.exercises[0].sets.map(\.completedAt), [t1, t2])
        XCTAssertEqual(session.exercises[1].sets.map(\.completedAt), [t3])
        XCTAssertEqual(session.exercises.flatMap(\.sets).map(\.doneOrder), [0, 1, 2])
        XCTAssertEqual(session.completionCounter, 3)
        XCTAssertEqual(session.lastCompletionDate, t3)
        XCTAssertEqual(session.lastCompletedPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
    }

    func testCompletingDoesNotChangeWeightsOrReps() {
        var session = makeLegSession(sets: 2)
        let before = session.exercises.map { $0.sets.map(\.spec) }
        session.complete(6)
        XCTAssertEqual(session.exercises.map { $0.sets.map(\.spec) }, before)
        XCTAssertEqual(session.exercises.map(\.id).count, 3)
    }

    // MARK: - Progress of the cards

    func testProgressStatesMatchTheSketch() {
        // Sketch: "Присед ✓", "Разведение ✓", "Румынка ○" (в процессе), "Зашагивание" (далее).
        var session = makeSession([
            (Ex.squat, specs(2, 100, 5)),
            (Ex.legPress, specs(2, 140, 12)),
            (Ex.rdl, specs(2, 30, 10)),
            (Ex.bench, specs(2, 20, 10)),
        ])
        session.complete(5)

        XCTAssertEqual((0..<4).map { session.progress(ofExerciseAt: $0) }, [.done, .done, .current, .upcoming])
        XCTAssertEqual(session.exercises.map { session.progress(of: $0.id) }, [.done, .done, .current, .upcoming])
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 2, setIndex: 1))
    }

    func testProgressOfUnknownExerciseIsUpcoming() {
        let session = makeLegSession()
        XCTAssertEqual(session.progress(ofExerciseAt: -1), .upcoming)
        XCTAssertEqual(session.progress(ofExerciseAt: 3), .upcoming)
        XCTAssertEqual(session.progress(of: UUID()), .upcoming)
    }

    func testPartlyDoneExerciseThatIsNotCurrentIsUpcoming() {
        var session = makeLegSession(sets: 2)
        session.complete(1)
        XCTAssertTrue(session.makeCurrent(session.exercises[1].id))

        XCTAssertEqual(session.progress(ofExerciseAt: 0), .upcoming, "One of two sets is not 'done'")
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .current)
        XCTAssertEqual(session.progress(ofExerciseAt: 2), .upcoming)
    }

    func testExerciseDerivedFlags() {
        var session = makeSession([(Ex.squat, specs(2, 100, 5))])
        XCTAssertEqual(session.exercises[0].doneCount, 0)
        XCTAssertFalse(session.exercises[0].isStarted)
        XCTAssertFalse(session.exercises[0].isCompleted)
        XCTAssertTrue(session.exercises[0].hasUndoneSets)

        session.complete(1)
        XCTAssertEqual(session.exercises[0].doneCount, 1)
        XCTAssertTrue(session.exercises[0].isStarted)
        XCTAssertFalse(session.exercises[0].isCompleted)
        XCTAssertEqual(session.exercises[0].doneSets.count, 1)

        session.complete(1)
        XCTAssertTrue(session.exercises[0].isCompleted)
        XCTAssertFalse(session.exercises[0].hasUndoneSets)

        let empty = SessionExercise(exerciseID: Ex.squat, sets: [])
        XCTAssertFalse(empty.isCompleted, "An exercise without sets is never 'done'")
        XCTAssertFalse(empty.isStarted)
        XCTAssertFalse(empty.hasUndoneSets)
    }

    // MARK: - Undo ("<")

    func testUndoOnFreshSessionFails() {
        var session = makeLegSession()
        let snapshot = session
        XCTAssertFalse(session.undoLastSet())
        XCTAssertEqual(session, snapshot)
    }

    func testUndoMakesThePreviousSetCurrentAgain() {
        var session = makeSession([(Ex.squat, specs(3, 100, 5))])
        let firstID = session.exercises[0].sets[0].id
        let secondID = session.exercises[0].sets[1].id
        session.complete(2)

        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.doneSets, 1)
        XCTAssertEqual(session.currentSet?.id, secondID)
        XCTAssertNil(session.exercises[0].sets[1].completedAt)
        XCTAssertNil(session.exercises[0].sets[1].doneOrder)
        XCTAssertTrue(session.exercises[0].sets[0].isDone, "Only the last completed set is reverted")
        XCTAssertEqual(session.lastCompletedPosition, SetPosition(exerciseIndex: 0, setIndex: 0))

        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentSet?.id, firstID)
        XCTAssertFalse(session.canUndo)
    }

    func testUndoCrossesTheExerciseBoundary() {
        var session = makeSession([(Ex.squat, specs(2, 100, 5)), (Ex.legPress, specs(2, 140, 12))])
        let lastSquatSet = session.exercises[0].sets[1].id
        session.complete(2)
        XCTAssertEqual(session.currentExerciseIndex, 1)

        XCTAssertTrue(session.undoLastSet())

        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.currentSet?.id, lastSquatSet)
        XCTAssertEqual(session.cursorExerciseID, session.exercises[0].id)
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .current)
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .upcoming)
    }

    func testUndoRepeatedlyDownToZeroVisitsSetsInReverseOrder() {
        var session = makeLegSession(sets: 2)
        var completed: [UUID] = []
        while let current = session.currentSet {
            completed.append(current.id)
            session.complete(1)
        }
        XCTAssertEqual(completed.count, 6)
        XCTAssertTrue(session.isAllDone)

        for expected in completed.reversed() {
            XCTAssertTrue(session.canUndo)
            XCTAssertTrue(session.undoLastSet())
            XCTAssertEqual(session.currentSet?.id, expected, "Undo must return exactly the previously completed set")
        }

        XCTAssertEqual(session.doneSets, 0)
        XCTAssertFalse(session.canUndo)
        XCTAssertFalse(session.undoLastSet())
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertTrue(session.exercises.flatMap(\.sets).allSatisfy { $0.completedAt == nil && $0.doneOrder == nil })
    }

    func testUndoAfterEverythingIsDoneRevivesTheLastSet() {
        var session = makeSession([(Ex.squat, specs(1, 100, 5)), (Ex.legPress, specs(1, 140, 12))])
        session.complete(2)
        XCTAssertTrue(session.isAllDone)

        XCTAssertTrue(session.undoLastSet())

        XCTAssertFalse(session.isAllDone)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
        XCTAssertEqual(session.progress(ofExerciseAt: 1), .current)
    }

    func testCompleteAfterUndoCompletesTheSameSetWithANewOrder() {
        var session = makeSession([(Ex.squat, specs(2, 100, 5)), (Ex.legPress, specs(1, 140, 12))])
        session.complete(2)
        let undoneID = session.exercises[0].sets[1].id
        session.undoLastSet()

        let later = sessionStart.addingTimeInterval(900)
        XCTAssertTrue(session.completeCurrentSet(at: later))

        XCTAssertEqual(session.exercises[0].sets[1].id, undoneID)
        XCTAssertEqual(session.exercises[0].sets[1].completedAt, later)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
        let orders = session.exercises.flatMap(\.sets).compactMap(\.doneOrder)
        XCTAssertEqual(Set(orders).count, orders.count, "Completion orders must stay unique")
        XCTAssertEqual(session.lastCompletedPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
    }

    func testUndoKeepsEditedValues() {
        var session = makeSession([(Ex.squat, specs(2, 100, 5))])
        let exercise = session.exercises[0]
        session.updateSet(exerciseID: exercise.id, setID: exercise.sets[0].id, weight: 105, reps: 4, propagate: false)
        session.complete(1)
        session.undoLastSet()

        XCTAssertEqual(session.specs(at: 0), [spec(105, 4), spec(100, 5)])
    }

    // MARK: - Jumping between exercises ("Делать сейчас")

    func testMakeCurrentJumpsToALaterExercise() {
        var session = makeLegSession(sets: 2)
        let third = session.exercises[2].id

        XCTAssertTrue(session.makeCurrent(third))

        XCTAssertEqual(session.cursorExerciseID, third)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 2, setIndex: 0))
        XCTAssertEqual((0..<3).map { session.progress(ofExerciseAt: $0) }, [.upcoming, .upcoming, .current])
    }

    func testFinishingTheJumpedLastExerciseWrapsToTheEarliestUnfinished() {
        var session = makeLegSession(sets: 2)
        session.makeCurrent(session.exercises[2].id)

        session.complete(1)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 2, setIndex: 1), "Stay on the exercise until it is finished")

        session.complete(1)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertEqual((0..<3).map { session.progress(ofExerciseAt: $0) }, [.current, .upcoming, .done])
    }

    func testFinishingAJumpedMiddleExerciseContinuesDownwardsThenWraps() {
        var session = makeLegSession(sets: 1)
        session.makeCurrent(session.exercises[1].id)

        session.complete(1)
        XCTAssertEqual(session.currentExerciseIndex, 2, "The next unfinished exercise below comes first")

        session.complete(1)
        XCTAssertEqual(session.currentExerciseIndex, 0, "Then the skipped one from the top")

        session.complete(1)
        XCTAssertTrue(session.isAllDone)
    }

    func testWrapSkipsExercisesThatAreAlreadyDone() {
        var session = makeSession([
            (Ex.squat, specs(1, 100, 5)),
            (Ex.legPress, specs(1, 140, 12)),
            (Ex.rdl, specs(1, 60, 10)),
            (Ex.bench, specs(1, 60, 8)),
        ])
        session.complete(1) // squat done, on leg press
        session.makeCurrent(session.exercises[3].id)
        session.complete(1) // bench done → wraps, skips the finished squat

        XCTAssertEqual(session.currentExerciseIndex, 1)
    }

    func testJumpingAwayKeepsPartialProgressOfTheLeftExercise() {
        var session = makeLegSession(sets: 3)
        session.complete(1)
        session.makeCurrent(session.exercises[1].id)
        session.complete(1)

        XCTAssertTrue(session.makeCurrent(session.exercises[0].id))

        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertEqual(session.doneMap, [[true, false, false], [true, false, false], [false, false, false]])
    }

    func testMakeCurrentIsRefusedForFinishedOrUnknownExercises() {
        var session = makeLegSession(sets: 1)
        session.complete(1)
        let snapshot = session

        XCTAssertFalse(session.makeCurrent(session.exercises[0].id), "A finished exercise cannot become current")
        XCTAssertFalse(session.makeCurrent(UUID()))
        XCTAssertEqual(session, snapshot)
    }

    func testMakeCurrentOnTheCurrentExerciseChangesNothing() {
        var session = makeLegSession()
        let snapshot = session
        XCTAssertTrue(session.makeCurrent(session.exercises[0].id))
        XCTAssertEqual(session, snapshot)
    }

    func testUndoAfterAJumpReturnsToTheTrulyLastCompletedSet() {
        var session = makeLegSession(sets: 2)
        session.complete(1)
        let completedID = session.exercises[0].sets[0].id
        session.makeCurrent(session.exercises[2].id)

        XCTAssertTrue(session.undoLastSet())

        XCTAssertEqual(session.currentSet?.id, completedID)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertEqual(session.doneSets, 0)
    }

    func testUndoFollowsCompletionOrderAcrossInterleavedExercises() {
        var session = makeLegSession(sets: 2)
        let squat = session.exercises[0]
        let rdl = session.exercises[2]

        session.complete(1)                 // squat 1
        session.makeCurrent(rdl.id)
        session.complete(1)                 // rdl 1
        session.makeCurrent(squat.id)
        session.complete(1)                 // squat 2 → squat finished, moves on to leg press
        XCTAssertEqual(session.currentExerciseIndex, 1)

        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentSet?.id, squat.sets[1].id)

        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentSet?.id, rdl.sets[0].id)
        XCTAssertEqual(session.currentExerciseIndex, 2)

        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentSet?.id, squat.sets[0].id)
        XCTAssertFalse(session.canUndo)
    }

    func testCompleteAfterUndoAcrossAJumpContinuesFromTheRestoredExercise() {
        var session = makeLegSession(sets: 1)
        session.complete(1)                         // squat
        session.makeCurrent(session.exercises[2].id)
        session.undoLastSet()                       // back on squat
        session.complete(1)                         // squat again

        XCTAssertEqual(session.currentExerciseIndex, 1, "After the restored exercise the flow continues with the next one")
    }

    // MARK: - Duration

    func testDurationOfRunningAndFinishedSession() {
        var session = makeLegSession()
        XCTAssertEqual(session.duration(now: sessionStart.addingTimeInterval(627)), 627)
        XCTAssertEqual(session.duration(now: sessionStart.addingTimeInterval(-50)), 0, "A clock that went backwards must not give a negative time")

        session.finishedAt = sessionStart.addingTimeInterval(3_000)
        XCTAssertTrue(session.isFinished)
        XCTAssertEqual(session.duration(now: sessionStart.addingTimeInterval(99_999)), 3_000)
    }
}
