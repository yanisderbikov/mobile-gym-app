import XCTest
@testable import GymCore

/// The running workout is saved after every tap, so it must survive encoding at any moment,
/// and files written by an older build (without the newer optional keys) must still open.
final class SessionCodableTests: XCTestCase {
    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    private func roundTrip(_ session: WorkoutSession) throws -> WorkoutSession {
        let data = try makeEncoder().encode(session)
        return try makeDecoder().decode(WorkoutSession.self, from: data)
    }

    private func decodeSession(_ json: String) throws -> WorkoutSession {
        try makeDecoder().decode(WorkoutSession.self, from: Data(json.utf8))
    }

    // MARK: - Round trip

    func testRoundTripOfAFreshSession() throws {
        let session = makeLegSession(sets: 3)
        XCTAssertEqual(try roundTrip(session), session)
    }

    func testRoundTripMidWorkout() throws {
        var session = makeSession([
            (Ex.squat, specs(4, 100, 5)),
            (Ex.legPress, specs(3, 140, 12)),
            (Ex.pullUp, specs(2, 0, 8)),
        ])
        session.complete(2)
        let squat = session.exercises[0]
        session.updateSet(exerciseID: squat.id, setID: squat.sets[2].id, weight: 102.5, reps: 4)
        session.swapExercise(squat.id, to: Ex.rdl, plannedSets: [spec(62.5, 10)])   // split
        session.makeCurrent(session.exercises[3].id)                                // jump to pull-ups
        session.complete(1)
        session.addSet(toExercise: session.exercises[2].id)

        let decoded = try roundTrip(session)

        XCTAssertEqual(decoded, session)
        XCTAssertEqual(decoded.currentPosition, session.currentPosition)
        XCTAssertEqual(decoded.lastCompletedPosition, session.lastCompletedPosition)
        XCTAssertEqual(decoded.cursorExerciseID, session.cursorExerciseID)
        XCTAssertEqual(decoded.completionCounter, session.completionCounter)
        XCTAssertEqual(decoded.exercises.map(\.updatesPlan), [false, false, true, true])
        XCTAssertEqual(decoded.exercises[1].replacedExerciseID, Ex.squat)
        XCTAssertEqual(decoded.lastCompletionDate, session.lastCompletionDate)
    }

    func testDecodedSessionBehavesLikeTheOriginal() throws {
        var original = makeLegSession(sets: 2)
        original.complete(3)
        var decoded = try roundTrip(original)

        let date = sessionStart.addingTimeInterval(3_600)
        original.completeCurrentSet(at: date)
        decoded.completeCurrentSet(at: date)
        XCTAssertEqual(decoded, original)

        original.undoLastSet()
        original.undoLastSet()
        decoded.undoLastSet()
        decoded.undoLastSet()
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
    }

    func testRoundTripOfAllDoneAndFinishedSession() throws {
        var session = makeLegSession(sets: 1)
        session.complete(3)
        XCTAssertEqual(try roundTrip(session), session)

        session.finishedAt = sessionStart.addingTimeInterval(2_700)
        session.cursorExerciseID = nil
        let decoded = try roundTrip(session)
        XCTAssertEqual(decoded, session)
        XCTAssertTrue(decoded.isFinished)
        XCTAssertEqual(decoded.duration(now: .distantFuture), 2_700)
    }

    func testRoundTripOfAnEmptySession() throws {
        let session = makeSession([])
        XCTAssertEqual(try roundTrip(session), session)
    }

    // MARK: - Older files

    private let legacyJSON = """
    {
      "id": "11111111-1111-1111-1111-111111111111",
      "startedAt": 1800000000000,
      "exercises": [
        {
          "id": "22222222-2222-2222-2222-222222222222",
          "exerciseID": "squat-barbell",
          "sets": [
            {"id": "AAAAAAAA-0000-0000-0000-000000000001", "weight": 100, "reps": 5, "doneOrder": 0, "completedAt": 1800000060000},
            {"id": "AAAAAAAA-0000-0000-0000-000000000002", "weight": 100, "reps": 5}
          ]
        },
        {
          "id": "33333333-3333-3333-3333-333333333333",
          "exerciseID": "leg-press",
          "sets": [
            {"id": "AAAAAAAA-0000-0000-0000-000000000003", "weight": 140.5, "reps": 12}
          ]
        }
      ]
    }
    """

    func testDecodingWithoutTheNewerOptionalKeys() throws {
        let session = try decodeSession(legacyJSON)

        XCTAssertEqual(session.id, UUID(uuidString: "11111111-1111-1111-1111-111111111111"))
        XCTAssertEqual(session.title, "Тренировка")
        XCTAssertNil(session.workoutID)
        XCTAssertNil(session.finishedAt)
        XCTAssertEqual(session.startedAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertNil(session.cursorExerciseID)
        XCTAssertEqual(session.completionCounter, 1, "The counter is rebuilt from the completed sets")
        XCTAssertEqual(session.exercises.map(\.updatesPlan), [true, true])
        XCTAssertEqual(session.exercises.map(\.replacedExerciseID), [nil, nil])
        XCTAssertEqual(session.exercises[0].sets[0].completedAt, Date(timeIntervalSince1970: 1_800_000_060))
        XCTAssertEqual(session.specs(at: 1), [spec(140.5, 12)])

        XCTAssertEqual(session.doneSets, 1)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1), "Without a saved cursor the first unfinished exercise is current")
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .current)
        XCTAssertTrue(session.canUndo)
    }

    func testLegacySessionContinuesNormally() throws {
        var session = try decodeSession(legacyJSON)

        XCTAssertTrue(session.completeCurrentSet(at: sessionStart.addingTimeInterval(120)))
        XCTAssertEqual(session.exercises[0].sets[1].doneOrder, 1)
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))

        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1))
        XCTAssertTrue(session.undoLastSet())
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 0))
        XCTAssertFalse(session.canUndo)
    }

    func testAddingToALegacySessionDoesNotMoveTheCurrentExercise() throws {
        // No saved cursor: squat is current because it is the first unfinished exercise.
        var session = try decodeSession(legacyJSON)
        XCTAssertTrue(session.addSet(toExercise: session.exercises[1].id))
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1), "Adding a set to leg press must not jump there")

        var other = try decodeSession(legacyJSON)
        other.appendExercise(exerciseID: Ex.bench, sets: specs(2, 60, 8))
        XCTAssertEqual(other.currentPosition, SetPosition(exerciseIndex: 0, setIndex: 1), "Adding an exercise must not jump there")
    }

    func testSwapOnALegacySessionMovesToTheAnalog() throws {
        var session = try decodeSession(legacyJSON)
        XCTAssertTrue(session.swapExercise(session.exercises[0].id, to: Ex.rdl, plannedSets: specs(3, 60, 10)))
        XCTAssertEqual(session.exerciseIDs, [Ex.squat, Ex.rdl, Ex.legPress])
        XCTAssertEqual(session.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
    }

    func testCompletionCounterIsRepairedWhenItIsBehindTheSets() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "Спина",
          "startedAt": 1800000000000,
          "completionCounter": 1,
          "exercises": [
            {
              "id": "22222222-2222-2222-2222-222222222222",
              "exerciseID": "lat-pulldown",
              "sets": [
                {"id": "AAAAAAAA-0000-0000-0000-000000000001", "weight": 45, "reps": 12, "doneOrder": 3},
                {"id": "AAAAAAAA-0000-0000-0000-000000000002", "weight": 45, "reps": 12, "doneOrder": 7},
                {"id": "AAAAAAAA-0000-0000-0000-000000000003", "weight": 45, "reps": 12}
              ]
            }
          ]
        }
        """
        var session = try decodeSession(json)
        XCTAssertEqual(session.title, "Спина")
        XCTAssertEqual(session.completionCounter, 8)

        session.completeCurrentSet(at: sessionStart)
        XCTAssertEqual(session.exercises[0].sets[2].doneOrder, 8)
        XCTAssertTrue(session.undoLastSet())
        XCTAssertFalse(session.exercises[0].sets[2].isDone, "Undo reverts the set completed last, not an older one")
        XCTAssertTrue(session.exercises[0].sets[1].isDone)
    }

    func testExerciseWithoutSetsKeyDecodesAndIsNeverCurrent() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "startedAt": 1800000000000,
          "exercises": [
            {"id": "22222222-2222-2222-2222-222222222222", "exerciseID": "squat-barbell"},
            {
              "id": "33333333-3333-3333-3333-333333333333",
              "exerciseID": "leg-press",
              "sets": [{"id": "AAAAAAAA-0000-0000-0000-000000000003", "weight": 140, "reps": 12}]
            }
          ]
        }
        """
        let session = try decodeSession(json)
        XCTAssertTrue(session.exercises[0].sets.isEmpty)
        XCTAssertEqual(session.currentExerciseIndex, 1)
        XCTAssertEqual(session.progress(ofExerciseAt: 0), .upcoming)
        XCTAssertFalse(session.isAllDone)
    }

    func testSessionWithoutExercisesKeyDecodes() throws {
        let session = try decodeSession(#"{"id": "11111111-1111-1111-1111-111111111111", "startedAt": 1800000000000}"#)
        XCTAssertTrue(session.exercises.isEmpty)
        XCTAssertEqual(session.completionCounter, 0)
        XCTAssertNil(session.currentPosition)
    }

    func testUnknownKeysAreIgnored() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "startedAt": 1800000000000,
          "somethingFromTheFuture": {"a": 1},
          "exercises": [
            {
              "id": "22222222-2222-2222-2222-222222222222",
              "exerciseID": "squat-barbell",
              "restSeconds": 90,
              "sets": [{"id": "AAAAAAAA-0000-0000-0000-000000000001", "weight": 100, "reps": 5, "rpe": 8}]
            }
          ]
        }
        """
        let session = try decodeSession(json)
        XCTAssertEqual(session.specs(at: 0), [spec(100, 5)])
    }

    func testSessionWithoutIdentityIsRejected() {
        XCTAssertThrowsError(try decodeSession(#"{"startedAt": 1800000000000, "exercises": []}"#))
        XCTAssertThrowsError(try decodeSession(#"{"id": "11111111-1111-1111-1111-111111111111", "exercises": []}"#))
    }
}
