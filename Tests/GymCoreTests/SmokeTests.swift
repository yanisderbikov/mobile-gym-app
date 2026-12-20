import XCTest
@testable import GymCore

final class SmokeTests: XCTestCase {
    func testStartCompleteUndoFinish() {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let persistence = MemoryPersistence()
        let store = AppStore(persistence: persistence, now: { clock })
        store.completeOnboarding(UserProfile(gender: .male, weightKg: 80, heightCm: 180))
        let workout = store.createWorkout(name: "Ноги", exerciseIDs: ["squat-barbell", "leg-press"])
        XCTAssertTrue(store.startSession(workoutID: workout.id))
        XCTAssertEqual(store.activeSession?.totalSets, 6)

        store.completeCurrentSet()
        XCTAssertEqual(store.activeSession?.doneSets, 1)
        store.undoLastSet()
        XCTAssertEqual(store.activeSession?.doneSets, 0)

        let exercise = store.activeSession!.exercises[0]
        store.updateSessionSet(exerciseID: exercise.id, setID: exercise.sets[0].id, weight: 100)
        XCTAssertEqual(store.activeSession?.exercises[0].sets.map(\.weight), [100, 100, 100])

        for _ in 0..<6 {
            clock.addTimeInterval(60)
            store.completeCurrentSet()
        }
        XCTAssertEqual(store.activeSession?.isAllDone, true)
        let summary = store.finishSession()
        XCTAssertEqual(summary?.doneSets, 6)
        XCTAssertNil(store.activeSession)
        XCTAssertEqual(store.history.count, 1)
        XCTAssertEqual(store.planSpecs(for: "squat-barbell"), [SetSpec](repeating: SetSpec(weight: 100, reps: 10), count: 3))

        // A fresh store sees the same data.
        let reloaded = AppStore(persistence: persistence, now: { clock })
        XCTAssertEqual(reloaded.history.count, 1)
        XCTAssertEqual(reloaded.planSpecs(for: "squat-barbell").first?.weight, 100)
    }
}
