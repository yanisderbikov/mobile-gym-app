import XCTest
@testable import GymCore

/// Statistics per exercise and the summary of a finished workout.
final class StatsTests: XCTestCase {
    private let day: TimeInterval = 86_400
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func at(_ dayIndex: Double) -> Date {
        base.addingTimeInterval(dayIndex * day)
    }

    private func summary(
        of session: WorkoutSession,
        history: [WorkoutSession],
        bodyWeight: Double? = 80,
        now: Date? = nil
    ) -> SessionSummary {
        StatsEngine.summary(
            for: session,
            history: history,
            bodyWeightKg: bodyWeight,
            isBodyweight: { $0 == Ex.pullUp },
            now: now ?? at(100)
        )
    }

    // MARK: - Exercise history

    func testStatsOfAnExerciseWithoutHistoryAreEmpty() {
        let other = finishedSession(start: at(0), done: [(Ex.bench, specs(3, 60, 8))])
        let stats = StatsEngine.stats(for: Ex.squat, in: [other])

        XCTAssertTrue(stats.isEmpty)
        XCTAssertEqual(stats, .empty)
        XCTAssertEqual(stats.sessionsCount, 0)
        XCTAssertNil(stats.last)
        XCTAssertNil(stats.bestWeight)
        XCTAssertNil(stats.bestSet)
        XCTAssertNil(stats.bestReps)
        XCTAssertTrue(StatsEngine.stats(for: Ex.squat, in: []).isEmpty)
    }

    func testPointsAreSortedOldestToNewestWhateverTheHistoryOrder() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, specs(3, 80, 8))])
        let s2 = finishedSession(start: at(7), done: [(Ex.squat, specs(3, 85, 8))])
        let s3 = finishedSession(start: at(14), done: [(Ex.squat, specs(3, 90, 8))])

        for history in [[s1, s2, s3], [s3, s2, s1], [s2, s3, s1]] {
            let stats = StatsEngine.stats(for: Ex.squat, in: history)
            XCTAssertEqual(stats.points.map(\.id), [s1.id, s2.id, s3.id])
            XCTAssertEqual(stats.points.map(\.topWeight), [80, 85, 90])
            XCTAssertEqual(stats.last?.id, s3.id)
            XCTAssertEqual(stats.sessionsCount, 3)
        }
    }

    func testPointDateIsTheFinishTimeOfTheSession() {
        let session = finishedSession(start: at(0), minutes: 50, done: [(Ex.squat, specs(1, 80, 8))])
        let stats = StatsEngine.stats(for: Ex.squat, in: [session])
        XCTAssertEqual(stats.points.first?.date, at(0).addingTimeInterval(50 * 60))
        XCTAssertEqual(stats.points.first?.id, session.id)
    }

    func testOnlyCompletedSetsCount() {
        let partly = finishedSession(start: at(0), exercises: [
            (id: Ex.squat, done: [spec(80, 8), spec(85, 6)], undone: [spec(200, 1)]),
            (id: Ex.legPress, done: [], undone: specs(3, 140, 12)),
        ])
        let skipped = finishedSession(start: at(7), exercises: [
            (id: Ex.squat, done: [], undone: specs(3, 300, 1)),
            (id: Ex.bench, done: specs(1, 60, 8), undone: []),
        ])

        let squat = StatsEngine.stats(for: Ex.squat, in: [skipped, partly])
        XCTAssertEqual(squat.points.count, 1, "A session where the exercise was only planned gives no point")
        XCTAssertEqual(squat.points.first?.sets, [spec(80, 8), spec(85, 6)])
        XCTAssertEqual(squat.bestWeight, 85, "A planned but not performed 200 кг is not a result")
        XCTAssertTrue(StatsEngine.stats(for: Ex.legPress, in: [skipped, partly]).isEmpty)
    }

    func testDuplicateEntriesOfAnExerciseInOneSessionAreMerged() {
        // Squat, then leg press, then squat again (e.g. after a mid-exercise swap back).
        let session = finishedSession(start: at(0), done: [
            (Ex.squat, [spec(100, 5), spec(100, 5)]),
            (Ex.legPress, specs(2, 140, 12)),
            (Ex.squat, [spec(90, 8)]),
        ])

        let stats = StatsEngine.stats(for: Ex.squat, in: [session])

        XCTAssertEqual(stats.points.count, 1, "One point per session")
        XCTAssertEqual(stats.points.first?.sets, [spec(100, 5), spec(100, 5), spec(90, 8)])
        XCTAssertEqual(stats.points.first?.totalReps, 18)
        let expectedVolume: Double = 1_000 + 720
        XCTAssertEqual(stats.points.first?.volume, expectedVolume)
    }

    func testMergedSetsAreInTheOrderTheyWerePerformed() {
        // Two squat cards; the user jumps to the lower one first.
        var session = makeSession([
            (Ex.squat, [spec(100, 5), spec(105, 3)]),
            (Ex.legPress, [spec(140, 12)]),
            (Ex.squat, [spec(60, 12)]),
        ])
        session.makeCurrent(session.exercises[2].id)
        session.complete(4)
        XCTAssertTrue(session.isAllDone)
        session.finishedAt = sessionStart.addingTimeInterval(1_800)

        let stats = StatsEngine.stats(for: Ex.squat, in: [session])

        XCTAssertEqual(stats.points.count, 1)
        XCTAssertEqual(stats.points.first?.sets, [spec(60, 12), spec(100, 5), spec(105, 3)], "Warm-up card first: that is how it was done")
        XCTAssertEqual(stats.bestSet, spec(105, 3))
    }

    func testStatsOfAnUnfinishedSessionUseItsStartDate() {
        // The engine accepts any list; a running session is dated by its start.
        var running = makeSession([(Ex.squat, specs(2, 100, 5))])
        running.complete(1)

        let stats = StatsEngine.stats(for: Ex.squat, in: [running])

        XCTAssertEqual(stats.points.first?.date, sessionStart)
        XCTAssertEqual(stats.points.first?.sets, [spec(100, 5)])
    }

    func testSessionsOfOtherExercisesDoNotMixIn() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, specs(2, 100, 5)), (Ex.legPress, specs(2, 300, 10))])
        let s2 = finishedSession(start: at(7), done: [(Ex.legPress, specs(1, 320, 8))])

        let squat = StatsEngine.stats(for: Ex.squat, in: [s2, s1])
        let legPress = StatsEngine.stats(for: Ex.legPress, in: [s2, s1])

        XCTAssertEqual(squat.sessionsCount, 1)
        XCTAssertEqual(squat.bestWeight, 100)
        XCTAssertEqual(legPress.sessionsCount, 2)
        XCTAssertEqual(legPress.points.map(\.topWeight), [300, 320])
        XCTAssertEqual(legPress.last?.totalReps, 8)
    }

    func testPointDerivedValues() {
        let point = ExerciseStatPoint(id: UUID(), date: at(0), sets: [spec(60, 12), spec(80, 10), spec(100, 6), spec(32.5, 15)])
        XCTAssertEqual(point.topWeight, 100)
        XCTAssertEqual(point.topReps, 15)
        XCTAssertEqual(point.totalReps, 43)
        let expectedVolume: Double = 720 + 800 + 600 + 487.5
        XCTAssertEqual(point.volume, expectedVolume)

        let empty = ExerciseStatPoint(id: UUID(), date: at(0), sets: [])
        XCTAssertEqual(empty.topWeight, 0)
        XCTAssertEqual(empty.topReps, 0)
        XCTAssertEqual(empty.totalReps, 0)
        XCTAssertEqual(empty.volume, 0)
    }

    func testBestWeightBestSetAndBestReps() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, [spec(100, 5), spec(110, 2)])])
        let s2 = finishedSession(start: at(7), done: [(Ex.squat, [spec(110, 4), spec(60, 20)])])
        let s3 = finishedSession(start: at(14), done: [(Ex.squat, [spec(105, 6)])])

        let stats = StatsEngine.stats(for: Ex.squat, in: [s3, s1, s2])

        XCTAssertEqual(stats.bestWeight, 110)
        XCTAssertEqual(stats.bestSet, spec(110, 4), "Same weight: the set with more reps is the best one")
        XCTAssertEqual(stats.bestReps, 20)
        XCTAssertEqual(stats.last?.sets, [spec(105, 6)])
    }

    func testBestValuesForABodyweightExercise() {
        let s1 = finishedSession(start: at(0), done: [(Ex.pullUp, [spec(0, 8), spec(0, 6)])])
        let s2 = finishedSession(start: at(7), done: [(Ex.pullUp, [spec(0, 10), spec(0, 7)])])

        let stats = StatsEngine.stats(for: Ex.pullUp, in: [s1, s2])

        XCTAssertEqual(stats.bestWeight, 0)
        XCTAssertEqual(stats.bestReps, 10)
        XCTAssertEqual(stats.bestSet, spec(0, 10))
    }

    // MARK: - Summary totals

    func testSummaryTotals() {
        let session = finishedSession(start: at(0), minutes: 52, exercises: [
            (id: Ex.squat, done: [spec(100, 5), spec(100, 5), spec(105, 3)], undone: [spec(105, 3)]),
            (id: Ex.legPress, done: specs(2, 140, 12), undone: []),
            (id: Ex.rdl, done: [], undone: specs(3, 60, 10)),
        ])

        let result = summary(of: session, history: [session])

        XCTAssertEqual(result.id, session.id)
        XCTAssertEqual(result.session, session)
        XCTAssertEqual(result.duration, 52 * 60)
        XCTAssertEqual(result.doneSets, 5)
        XCTAssertEqual(result.totalSets, 9)
        XCTAssertEqual(result.totalReps, 37)
        let expectedVolume: Double = 1_000 + 315 + 3_360
        XCTAssertEqual(result.volumeKg, expectedVolume)
        XCTAssertEqual(result.exercisesDone, 2, "RDL was not performed")
    }

    func testSummaryOfARunningSessionUsesNowForTheDuration() {
        var session = makeLegSession(sets: 1)
        session.complete(1)

        let result = summary(of: session, history: [], now: sessionStart.addingTimeInterval(627))

        XCTAssertEqual(result.duration, 627)
        XCTAssertEqual(result.doneSets, 1)
        XCTAssertEqual(result.totalSets, 3)
        XCTAssertEqual(result.exercisesDone, 1)
        XCTAssertEqual(result.volumeKg, 500)
    }

    func testSummaryOfASessionWithNothingDone() {
        let session = makeLegSession(sets: 2)
        let result = summary(of: session, history: [], now: sessionStart)
        XCTAssertEqual(result.doneSets, 0)
        XCTAssertEqual(result.totalReps, 0)
        XCTAssertEqual(result.volumeKg, 0)
        XCTAssertEqual(result.exercisesDone, 0)
        XCTAssertTrue(result.records.isEmpty)
    }

    func testBodyweightVolumeIncludesTheBodyWeight() {
        let session = finishedSession(start: at(0), done: [
            (Ex.pullUp, [spec(0, 10), spec(10, 5)]),
            (Ex.latPulldown, [spec(45, 12)]),
        ])

        let withProfile = summary(of: session, history: [], bodyWeight: 80)
        let withBody: Double = 800 + 450 + 540
        XCTAssertEqual(withProfile.volumeKg, withBody, "Pull-ups lift the body plus the added weight")

        let withoutWeight = summary(of: session, history: [], bodyWeight: nil)
        let addedOnly: Double = 50 + 540
        XCTAssertEqual(withoutWeight.volumeKg, addedOnly, "Unknown body weight: only the added weight counts")
        XCTAssertEqual(withProfile.totalReps, 27)
    }

    func testStoreSummaryUsesTheProfileWeightAndTheCatalog() {
        let session = finishedSession(start: at(0), done: [(Ex.pullUp, [spec(0, 10)]), (Ex.squat, [spec(100, 5)])])
        let env = makeEnv(
            profile: UserProfile(gender: .female, weightKg: 60),
            persistence: MemoryPersistence(history: [session])
        )
        XCTAssertEqual(env.store.summary(for: session).volumeKg, 1_100)

        env.store.updateProfile { $0.weightKg = nil }
        XCTAssertEqual(env.store.summary(for: session).volumeKg, 500)
    }

    // MARK: - Records

    func testNoRecordOnTheFirstEverPerformance() {
        let first = finishedSession(start: at(0), done: [(Ex.squat, specs(3, 100, 5)), (Ex.pullUp, specs(2, 0, 12))])
        XCTAssertTrue(summary(of: first, history: [first]).records.isEmpty)
        XCTAssertTrue(summary(of: first, history: []).records.isEmpty)
    }

    func testWeightRecordAgainstEarlierSessions() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, specs(3, 80, 8))])
        let s2 = finishedSession(start: at(7), done: [(Ex.squat, [spec(80, 8), spec(85, 6)])])
        let s3 = finishedSession(start: at(14), done: [(Ex.squat, [spec(90, 5), spec(92.5, 3), spec(80, 8)])])

        let result = summary(of: s3, history: [s3, s2, s1])

        XCTAssertEqual(result.records, [SessionRecord(exerciseID: Ex.squat, kind: .weight, value: 92.5, previous: 85)])
        XCTAssertEqual(result.records.first?.id, Ex.squat)
    }

    func testRecordsIgnoreLaterSessions() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, specs(3, 80, 8))])
        let s2 = finishedSession(start: at(7), done: [(Ex.squat, specs(3, 100, 5))])
        let s3 = finishedSession(start: at(14), done: [(Ex.squat, specs(3, 120, 3))])

        // Opening the second workout from the history: the later 120 кг must not cancel its record.
        let result = summary(of: s2, history: [s3, s2, s1])

        XCTAssertEqual(result.records, [SessionRecord(exerciseID: Ex.squat, kind: .weight, value: 100, previous: 80)])
        XCTAssertTrue(summary(of: s1, history: [s3, s2, s1]).records.isEmpty, "The very first workout never has a record")
    }

    func testNoRecordWhenTheWeightIsNotHigher() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, specs(3, 100, 5))])
        let same = finishedSession(start: at(7), done: [(Ex.squat, specs(3, 100, 8))])
        let lower = finishedSession(start: at(14), done: [(Ex.squat, specs(3, 95, 12))])

        XCTAssertTrue(summary(of: same, history: [same, s1]).records.isEmpty, "More reps with the same weight is not a weight record")
        XCTAssertTrue(summary(of: lower, history: [lower, same, s1]).records.isEmpty)
    }

    func testTheSessionItselfIsNotItsOwnPreviousResult() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, specs(3, 80, 8))])
        let s2 = finishedSession(start: at(7), done: [(Ex.squat, specs(3, 90, 8))])

        // The store asks for the summary after the session was already inserted into the history.
        XCTAssertEqual(summary(of: s2, history: [s2, s1]).records.count, 1)
        XCTAssertEqual(summary(of: s2, history: [s1]).records.count, 1)
    }

    func testRepsRecordForAnExerciseDoneWithoutWeight() {
        let s1 = finishedSession(start: at(0), done: [(Ex.pullUp, [spec(0, 8), spec(0, 6)])])
        let s2 = finishedSession(start: at(7), done: [(Ex.pullUp, [spec(0, 7), spec(0, 10)])])
        let s3 = finishedSession(start: at(14), done: [(Ex.pullUp, [spec(0, 10), spec(0, 9)])])

        XCTAssertEqual(
            summary(of: s2, history: [s2, s1]).records,
            [SessionRecord(exerciseID: Ex.pullUp, kind: .reps, value: 10, previous: 8)]
        )
        XCTAssertTrue(summary(of: s3, history: [s3, s2, s1]).records.isEmpty, "Ten reps again is not a new record")
    }

    func testAddedWeightBeatsBodyweightOnlyAsAWeightRecord() {
        let s1 = finishedSession(start: at(0), done: [(Ex.pullUp, [spec(0, 12)])])
        let s2 = finishedSession(start: at(7), done: [(Ex.pullUp, [spec(5, 6)])])
        let s3 = finishedSession(start: at(14), done: [(Ex.pullUp, [spec(0, 20)])])

        XCTAssertEqual(
            summary(of: s2, history: [s2, s1]).records,
            [SessionRecord(exerciseID: Ex.pullUp, kind: .weight, value: 5, previous: 0)]
        )
        XCTAssertTrue(summary(of: s3, history: [s3, s2, s1]).records.isEmpty, "Once weight was used, plain reps are not compared any more")
    }

    func testRecordsFollowTheSessionOrderAndMergeDuplicateEntries() {
        let s1 = finishedSession(start: at(0), done: [
            (Ex.squat, specs(3, 80, 8)),
            (Ex.bench, specs(3, 60, 8)),
            (Ex.pullUp, specs(2, 0, 8)),
            (Ex.legPress, specs(3, 140, 12)),
        ])
        let s2 = finishedSession(start: at(7), done: [
            (Ex.pullUp, [spec(0, 9)]),
            (Ex.squat, [spec(80, 8)]),
            (Ex.legPress, specs(3, 140, 15)),
            (Ex.bench, specs(3, 62.5, 6)),
            (Ex.squat, [spec(85, 5)]),
        ])

        let result = summary(of: s2, history: [s2, s1])

        XCTAssertEqual(result.records, [
            SessionRecord(exerciseID: Ex.pullUp, kind: .reps, value: 9, previous: 8),
            SessionRecord(exerciseID: Ex.squat, kind: .weight, value: 85, previous: 80),
            SessionRecord(exerciseID: Ex.bench, kind: .weight, value: 62.5, previous: 60),
        ])
        XCTAssertEqual(Set(result.records.map(\.id)).count, result.records.count, "One record per exercise at most")
    }

    func testANewExerciseInALaterSessionHasNoRecord() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, specs(3, 80, 8))])
        let s2 = finishedSession(start: at(7), done: [(Ex.squat, specs(3, 85, 8)), (Ex.bench, specs(3, 100, 5))])

        XCTAssertEqual(summary(of: s2, history: [s2, s1]).records.map(\.exerciseID), [Ex.squat])
    }

    func testUndoneHeavySetsDoNotMakeARecord() {
        let s1 = finishedSession(start: at(0), done: [(Ex.squat, specs(3, 80, 8))])
        let s2 = finishedSession(start: at(7), exercises: [(id: Ex.squat, done: [spec(80, 8)], undone: [spec(150, 1)])])

        XCTAssertTrue(summary(of: s2, history: [s2, s1]).records.isEmpty)
    }
}
