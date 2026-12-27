import XCTest
@testable import GymCore

final class WatchSyncTests: XCTestCase {
    func testOfflineStartOutOfOrderSetAndRepeatedDelivery() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let plan = WatchPlan(id: workout.id, name: workout.name, exercises: workout.exerciseIDs)
        let snapshot = WatchSnapshot(plans: [plan], targets: [Ex.squat: specs(3, 60, 10)])
        let session = snapshot.start(plan)
        var queue = WatchQueue()
        queue.append(.start(session), sessionID: session.id)
        let second = session.exercises[0].sets[1].id
        queue.append(.select(second), sessionID: session.id)
        queue.append(.edit(second, weight: 65, reps: 8), sessionID: session.id)
        let date = session.startedAt.addingTimeInterval(20)
        queue.append(.mark(second, done: true, date: date), sessionID: session.id)
        let data = try PropertyListEncoder().encode(queue)
        env.store.receive(try PropertyListDecoder().decode(WatchQueue.self, from: data))
        let active = try XCTUnwrap(env.store.activeSession)
        XCTAssertEqual(active, queue.projected(snapshot).active)
        XCTAssertEqual(active.exercises[0].sets[1].spec, spec(65, 8))
        XCTAssertEqual(active.currentSet?.id, session.currentSet?.id)
        XCTAssertEqual(active.restEnd(seconds: 120), date.addingTimeInterval(120))
        let reloaded = env.reloaded()
        reloaded.completeCurrentSet()
        reloaded.receive(queue)
        XCTAssertEqual(reloaded.activeSession?.doneSets, 2)
        queue.append(.skipRest(env.clock.now), sessionID: session.id)
        queue.append(.finish(date.addingTimeInterval(30)), sessionID: session.id)
        reloaded.receive(queue)
        let finished = env.reloaded()
        finished.receive(queue)
        XCTAssertNil(finished.activeSession)
        XCTAssertEqual(finished.history.count, 1)
        XCTAssertEqual(finished.history.first?.finishedAt, date.addingTimeInterval(30))
        XCTAssertEqual(finished.planSpecs(for: Ex.squat)[1], spec(65, 8))
    }

    func testRestSettingsAndSnapshotRoundTrip() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Жим", exerciseIDs: [Ex.bench])
        XCTAssertEqual(workout.restDuration, 120)
        env.store.setRest(75, for: workout.id)
        XCTAssertEqual(env.reloaded().workout(workout.id)?.restDuration, 75)
        XCTAssertEqual(env.store.duplicateWorkout(workout.id)?.restDuration, 75)
        env.store.startSession(workoutID: workout.id)
        env.store.completeCurrentSet()
        var session = try XCTUnwrap(env.store.activeSession)
        XCTAssertNil(session.restEnd(seconds: 0))
        XCTAssertEqual(session.restEnd(seconds: 75), env.clock.now.addingTimeInterval(75))
        WatchAction.skipRest(env.clock.now).apply(to: &session)
        XCTAssertNil(session.restEnd(seconds: 75))
        let snapshot = WatchSnapshot(previous: [Ex.bench: [nil, spec(10, 5)]], active: session)
        let data = try PropertyListEncoder().encode(snapshot)
        let decoded = try PropertyListDecoder().decode(WatchSnapshot.self, from: data)
        XCTAssertEqual(decoded.previous, snapshot.previous)
        XCTAssertEqual(decoded.active, session)
    }

    func testConcurrentStartsWaitForPhoneAndPreserveBothWorkouts() throws {
        let env = makeEnv()
        let plan = env.store.createWorkout(name: "Зал", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: plan.id)
        let phone = try XCTUnwrap(env.store.activeSession)
        let snapshot = WatchSnapshot(targets: [Ex.squat: specs(2, 50, 8)])
        let watch = snapshot.start(WatchPlan(id: plan.id, name: plan.name, exercises: plan.exerciseIDs))
        var queue = WatchQueue()
        queue.append(.start(watch), sessionID: watch.id)
        queue.append(.mark(try XCTUnwrap(watch.currentSet).id, done: true, date: Date()), sessionID: watch.id)
        queue.append(.finish(Date()), sessionID: watch.id)
        env.store.receive(queue)
        XCTAssertEqual(env.store.activeSession?.id, phone.id)
        XCTAssertNil(env.store.watchReceipts[queue.source])
        env.store.completeCurrentSet()
        _ = env.store.finishSession()
        env.store.receive(queue)
        XCTAssertEqual(Set(env.store.history.map(\.id)), [watch.id, phone.id])
        XCTAssertEqual(env.store.watchReceipts[queue.source], 3)
    }

    func testWatchRestSettingAndPhoneSkip() throws {
        let env = makeEnv()
        let plan = env.store.createWorkout(name: "Жим", exerciseIDs: [Ex.bench])
        var queue = WatchQueue()
        queue.append(.restDuration(plan.id, 90), sessionID: plan.id)
        env.store.receive(queue)
        XCTAssertEqual(env.reloaded().workout(plan.id)?.restDuration, 90)
        env.store.startSession(workoutID: plan.id)
        env.store.completeCurrentSet()
        env.store.skipRest()
        XCTAssertNil(env.reloaded().activeSession?.restEnd(seconds: 90))
        env.clock.advance(30)
        env.store.completeCurrentSet()
        XCTAssertEqual(env.store.activeSession?.restEnd(seconds: 90), env.clock.now.addingTimeInterval(90))
        env.store.completeCurrentSet()
        XCTAssertNil(env.store.activeSession?.restEnd(seconds: 90))
    }

    private func startedOnWatch(_ env: TestEnv, sets: [SetSpec], rest: Int = 120) -> (WatchQueue, WorkoutSession) {
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let session = WatchSnapshot(targets: [Ex.squat: sets])
            .start(WatchPlan(id: workout.id, name: workout.name, exercises: workout.exerciseIDs, restSeconds: rest))
        var queue = WatchQueue()
        queue.append(.start(session), sessionID: session.id)
        return (queue, session)
    }

    func testAWeightDialledOnTheWatchFollowsToTheNextSets() throws {
        let env = makeEnv()
        let (started, session) = startedOnWatch(env, sets: specs(3, 60, 10))
        var queue = started
        queue.append(.edit(session.exercises[0].sets[0].id, weight: 70, reps: nil, follows: true), sessionID: session.id)
        env.store.receive(queue)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(3, 70, 10))
    }

    func testAPhoneThatLostItsDataStillAcceptsTheWatch() throws {
        let env = makeEnv()
        let (started, session) = startedOnWatch(env, sets: specs(1, 60, 10))
        var queue = started
        queue.append(.mark(session.exercises[0].sets[0].id, done: true, date: Date()), sessionID: session.id)
        queue.append(.finish(Date()), sessionID: session.id)
        // Numbers 1...5 were confirmed by the data that is gone.
        queue.pending = queue.pending.map { WatchCommand(sequence: $0.sequence + 5, sessionID: $0.sessionID, action: $0.action) }
        env.store.receive(queue)
        XCTAssertEqual(env.store.history.map(\.id), [session.id])
        env.store.receive(queue)
        XCTAssertEqual(env.store.history.count, 1, "The same delivery again changes nothing")
    }

    func testALateSkipDoesNotBringBackARestSkippedOnThePhone() throws {
        let env = makeEnv()
        let (queue, _) = startedOnWatch(env, sets: specs(3, 60, 10))
        env.store.receive(queue)
        env.store.completeCurrentSet()
        let early = env.clock.now
        env.clock.advance(60)
        env.store.completeCurrentSet()
        env.store.skipRest()
        var session = try XCTUnwrap(env.store.activeSession)
        WatchAction.skipRest(early).apply(to: &session)
        XCTAssertNil(session.restEnd(seconds: 120))
    }

    func testTheRestLengthSurvivesDeletingTheWorkout() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setRest(45, for: workout.id)
        env.store.startSession(workoutID: workout.id)
        env.store.setRest(30, for: workout.id)
        env.store.deleteWorkout(workout.id)
        env.store.completeCurrentSet()
        let session = try XCTUnwrap(env.reloaded().activeSession)
        XCTAssertEqual(env.store.restEnd(of: session), env.clock.now.addingTimeInterval(30))
    }

    func testBodyweightSetsAreNotShownAsZeroKilograms() {
        // A snapshot of an older phone app: only the list of bodyweight exercises, no styles.
        let snapshot = WatchSnapshot(bodyweight: [Ex.pullUp])
        XCTAssertEqual(Fmt.setLine(spec(0, 12), snapshot.style(Ex.pullUp)), "Свой вес × 12")
        XCTAssertEqual(Fmt.setLine(spec(10, 8), snapshot.style(Ex.pullUp)), "+10 кг × 8")
        XCTAssertEqual(Fmt.setLine(spec(60, 8), snapshot.style(Ex.squat)), "60 кг × 8")
    }

    func testCrownStepsOfAnOlderWatchAppDoNotFlattenAPyramid() throws {
        let env = makeEnv()
        let (started, session) = startedOnWatch(env, sets: [spec(60, 8), spec(62.5, 8), spec(65, 8)])
        var queue = started
        for step in 1...40 {
            queue.append(.edit(session.exercises[0].sets[0].id, weight: 60 + Double(step) * 0.25, reps: nil), sessionID: session.id)
        }
        env.store.receive(queue)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0).map(\.weight), [70, 62.5, 65])
    }

    func testAnEditOfAnOlderWatchAppCanStillBeRead() throws {
        let data = try JSONEncoder().encode(WatchAction.edit(UUID(), weight: 60, reps: nil))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("follows"), "A missing mark is how old commands look")
        guard case .edit(_, let weight, _, let follows) = try JSONDecoder().decode(WatchAction.self, from: data) else { return XCTFail() }
        XCTAssertEqual(weight, 60)
        XCTAssertNil(follows)
    }

    func testNothingIsConfirmedDuringOnboarding() throws {
        let env = makeEnv()
        let (started, session) = startedOnWatch(env, sets: specs(1, 60, 10))
        var queue = started
        queue.append(.mark(session.exercises[0].sets[0].id, done: true, date: Date()), sessionID: session.id)
        queue.append(.finish(Date()), sessionID: session.id)
        let fresh = makeEnv(onboarded: false)
        fresh.store.receive(queue)
        XCTAssertTrue(fresh.store.savedReceipts.isEmpty)
        fresh.store.completeOnboarding(UserProfile(gender: .male))
        fresh.store.receive(queue)
        XCTAssertEqual(fresh.store.history.map(\.id), [session.id])
    }

    func testTheWatchKeepsItsWorkoutUntilThePhoneHasSavedIt() throws {
        let env = makeEnv()
        let (started, session) = startedOnWatch(env, sets: specs(1, 60, 10))
        var queue = started
        queue.append(.mark(session.exercises[0].sets[0].id, done: true, date: Date()), sessionID: session.id)
        queue.append(.finish(Date()), sessionID: session.id)
        env.persistence.failsToSave = true
        env.store.receive(queue)
        XCTAssertNil(env.store.savedReceipts[queue.source], "Not on disk: the watch must not delete it")
        // The app is closed, the disk has room again, the watch delivers the same queue once more.
        env.persistence.failsToSave = false
        let relaunched = env.reloaded()
        relaunched.receive(queue)
        XCTAssertEqual(relaunched.history.map(\.id), [session.id])
        XCTAssertEqual(relaunched.savedReceipts[queue.source], 3)
    }

    func testAGapInTheNumbersDoesNotBlockTheWatch() throws {
        let env = makeEnv()
        let (first, session) = startedOnWatch(env, sets: specs(2, 60, 10))
        env.store.receive(first)
        var later = first
        later.pending = [WatchCommand(
            sequence: 4, sessionID: session.id, action: .mark(session.exercises[0].sets[0].id, done: true, date: Date())
        )]
        env.store.receive(later)
        XCTAssertEqual(env.store.activeSession?.doneSets, 1)
        XCTAssertEqual(env.store.watchReceipts[first.source], 4)
    }
}
