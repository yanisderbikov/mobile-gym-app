import XCTest
@testable import GymCore

/// Thousands of random (but reproducible) button presses: whatever the user does in the gym, the session
/// must stay consistent and "<" must always bring back exactly the set that was completed last.
final class SessionFuzzTests: XCTestCase {
    private let pool = [Ex.squat, Ex.legPress, Ex.rdl, Ex.bench, Ex.latPulldown, Ex.pullUp]

    func testRandomActionSequencesKeepTheSessionConsistent() {
        for seed in 1...80 {
            run(seed: UInt64(seed), steps: 220)
        }
    }

    // MARK: - Driver

    private func run(seed: UInt64, steps: Int) {
        var rng = SeededGenerator(seed: seed)

        func randomSpecs(_ range: ClosedRange<Int>) -> [SetSpec] {
            let weight = Double(Int.random(in: 0...40, using: &rng)) * 2.5
            let reps = Int.random(in: 1...15, using: &rng)
            return specs(Int.random(in: range, using: &rng), weight, reps)
        }

        var session = makeSession((0..<Int.random(in: 1...4, using: &rng)).map { _ in
            (pool.randomElement(using: &rng)!, randomSpecs(1...4))
        })
        /// Model of what "<" must undo: ids of completed sets, oldest first.
        var completed: [UUID] = []
        var log: [String] = []

        func context() -> String {
            "seed \(seed), actions: \(log.suffix(12).joined(separator: " → "))"
        }

        for step in 0..<steps {
            let roll = Int.random(in: 0..<100, using: &rng)
            switch roll {
            case 0..<34:
                log.append("complete")
                let expected = session.currentSet?.id
                let result = session.completeCurrentSet(at: sessionStart.addingTimeInterval(Double(step + 1) * 30))
                XCTAssertEqual(result, expected != nil, context())
                if let expected {
                    completed.append(expected)
                }

            case 34..<54:
                log.append("undo")
                let expected = completed.popLast()
                let result = session.undoLastSet()
                XCTAssertEqual(result, expected != nil, context())
                if let expected {
                    XCTAssertEqual(session.currentSet?.id, expected, "Undo must restore the last completed set. \(context())")
                }

            case 54..<62:
                guard let target = session.exercises.randomElement(using: &rng) else { continue }
                log.append("makeCurrent")
                let result = session.makeCurrent(target.id)
                XCTAssertEqual(result, target.hasUndoneSets, context())
                if result {
                    XCTAssertEqual(session.currentExercise?.id, target.id, context())
                }

            case 62..<72:
                guard let e = session.exercises.indices.randomElement(using: &rng),
                      let s = session.exercises[e].sets.indices.randomElement(using: &rng) else { continue }
                log.append("edit")
                let before = session
                let exercise = session.exercises[e]
                let weight: Double? = Bool.random(using: &rng) ? Double(Int.random(in: 0...60, using: &rng)) * 2.5 : nil
                let reps: Int? = Bool.random(using: &rng) ? Int.random(in: 1...20, using: &rng) : nil
                session.updateSet(exerciseID: exercise.id, setID: exercise.sets[s].id, weight: weight, reps: reps)
                assertEditTouchedOnlyAllowedSets(before: before, after: session, exercise: e, set: s, context: context())

            case 72..<79:
                guard let target = session.exercises.randomElement(using: &rng) else { continue }
                log.append("addSet")
                let currentBefore = session.currentExercise?.id
                let result = session.addSet(toExercise: target.id)
                XCTAssertEqual(result, target.sets.count < Limits.maxSetsPerExercise, context())
                if result {
                    XCTAssertEqual(session.currentExercise?.id, currentBefore ?? target.id, context())
                    XCTAssertEqual(session.exercise(target.id)?.sets.last?.spec, target.sets.last?.spec, context())
                }

            case 79..<86:
                guard let target = session.exercises.randomElement(using: &rng),
                      let set = target.sets.randomElement(using: &rng) else { continue }
                log.append("removeSet")
                let currentBefore = session.currentExercise?.id
                let result = session.removeSet(set.id, fromExercise: target.id)
                XCTAssertEqual(result, target.sets.count > 1, context())
                if result {
                    completed.removeAll { $0 == set.id }
                    if let currentBefore, session.exercise(currentBefore)?.hasUndoneSets == true {
                        XCTAssertEqual(session.currentExercise?.id, currentBefore, "Cursor must not move while its exercise has sets left. \(context())")
                    }
                }

            case 86..<92:
                guard let target = session.exercises.randomElement(using: &rng) else { continue }
                log.append("swap")
                let newID = pool.randomElement(using: &rng)!
                let planned = Bool.random(using: &rng) ? randomSpecs(1...5) : []
                let before = session
                let result = session.swapExercise(target.id, to: newID, plannedSets: planned)
                XCTAssertEqual(result, target.exerciseID != newID && target.hasUndoneSets, context())
                if result {
                    XCTAssertEqual(session.exercises.count, before.exercises.count + (target.isStarted ? 1 : 0), context())
                    XCTAssertEqual(session.doneSets, before.doneSets, "A swap never loses completed sets. \(context())")
                    if target.isStarted {
                        XCTAssertEqual(session.totalSets, before.totalSets, "A split keeps the number of sets. \(context())")
                    }
                } else {
                    XCTAssertEqual(session, before, context())
                }

            case 92..<95:
                guard session.exercises.count > 1, let target = session.exercises.randomElement(using: &rng) else { continue }
                log.append("removeExercise")
                XCTAssertTrue(session.removeExercise(target.id), context())
                let removed = Set(target.sets.map(\.id))
                completed.removeAll { removed.contains($0) }

            default:
                guard session.exercises.count < 8 else { continue }
                log.append("append")
                let currentBefore = session.currentExercise?.id
                session.appendExercise(exerciseID: pool.randomElement(using: &rng)!, sets: randomSpecs(0...4))
                XCTAssertEqual(session.currentExercise?.id, currentBefore ?? session.exercises.last?.id, context())
            }

            assertInvariants(session, completed: completed, context: context())
            // Saved after every tap, so it must survive a round trip at any point (sampled: encoding is the slow part).
            if step % 5 == 0 || step == steps - 1 {
                assertCodableRoundTrip(session, context: context())
            }
        }
    }

    // MARK: - Checks

    private func assertEditTouchedOnlyAllowedSets(before: WorkoutSession, after: WorkoutSession, exercise e: Int, set s: Int, context: String) {
        XCTAssertEqual(after.cursorExerciseID, before.cursorExerciseID, context)
        XCTAssertEqual(after.completionCounter, before.completionCounter, context)
        for index in before.exercises.indices where index != e {
            XCTAssertEqual(after.exercises[index], before.exercises[index], "An edit must stay inside its exercise. \(context)")
        }
        let oldSets = before.exercises[e].sets
        let newSets = after.exercises[e].sets
        XCTAssertEqual(newSets.map(\.id), oldSets.map(\.id), context)
        XCTAssertEqual(newSets.map(\.doneOrder), oldSets.map(\.doneOrder), context)
        XCTAssertEqual(newSets.map(\.completedAt), oldSets.map(\.completedAt), context)
        for index in oldSets.indices where index != s {
            let mayFollow = index > s && !oldSets[index].isDone && !oldSets[s].isDone
            if !mayFollow {
                XCTAssertEqual(newSets[index].spec, oldSets[index].spec, "Set \(index) must not follow the edit of set \(s). \(context)")
            }
        }
    }

    private func assertInvariants(_ session: WorkoutSession, completed: [UUID], context: String) {
        var orders: [Int] = []
        var doneByOrder: [(order: Int, id: UUID)] = []

        for exercise in session.exercises {
            XCTAssertFalse(exercise.sets.isEmpty, "An exercise without sets. \(context)")
            XCTAssertLessThanOrEqual(exercise.sets.count, Limits.maxSetsPerExercise, context)
            var seenUndone = false
            var lastOrder = -1
            for set in exercise.sets {
                XCTAssertTrue((0...Limits.maxWeight).contains(set.weight), context)
                XCTAssertTrue((1...Limits.maxReps).contains(set.reps), context)
                if let order = set.doneOrder {
                    XCTAssertFalse(seenUndone, "A completed set below an uncompleted one. \(context)")
                    XCTAssertGreaterThan(order, lastOrder, "Sets must be completed top to bottom. \(context)")
                    XCTAssertNotNil(set.completedAt, context)
                    lastOrder = order
                    orders.append(order)
                    doneByOrder.append((order, set.id))
                } else {
                    seenUndone = true
                    XCTAssertNil(set.completedAt, context)
                }
            }
        }

        XCTAssertEqual(Set(orders).count, orders.count, "Duplicate completion order. \(context)")
        XCTAssertTrue(orders.allSatisfy { $0 < session.completionCounter }, context)
        XCTAssertEqual(Set(session.exercises.map(\.id)).count, session.exercises.count, context)
        let setIDs = session.exercises.flatMap(\.sets).map(\.id)
        XCTAssertEqual(Set(setIDs).count, setIDs.count, context)

        // The undo history is exactly the completed sets in completion order.
        XCTAssertEqual(doneByOrder.sorted { $0.order < $1.order }.map(\.id), completed, context)
        XCTAssertEqual(session.canUndo, !completed.isEmpty, context)
        if let position = session.lastCompletedPosition {
            XCTAssertEqual(session.exercises[position.exerciseIndex].sets[position.setIndex].id, completed.last, context)
        } else {
            XCTAssertTrue(completed.isEmpty, context)
        }

        // Current exercise and set.
        let hasUndone = session.exercises.contains(where: \.hasUndoneSets)
        XCTAssertEqual(session.currentExerciseIndex != nil, hasUndone, context)
        XCTAssertEqual(session.currentPosition != nil, hasUndone, context)
        XCTAssertEqual(session.cursorExerciseID, session.currentExercise?.id, "The saved cursor must be the current exercise. \(context)")
        XCTAssertEqual(session.isAllDone, !hasUndone && session.totalSets > 0, context)
        if let position = session.currentPosition {
            let exercise = session.exercises[position.exerciseIndex]
            XCTAssertFalse(exercise.sets[position.setIndex].isDone, context)
            XCTAssertEqual(position.setIndex, exercise.doneCount, "The current set is the first uncompleted one. \(context)")
        }

        // Cards: exactly one "current" while something is left, "done" only for completed exercises.
        let states = session.exercises.indices.map { session.progress(ofExerciseAt: $0) }
        XCTAssertEqual(states.filter { $0 == .current }.count, hasUndone ? 1 : 0, context)
        for (index, state) in states.enumerated() {
            switch state {
            case .done: XCTAssertTrue(session.exercises[index].isCompleted, context)
            case .current: XCTAssertEqual(index, session.currentExerciseIndex, context)
            case .upcoming: XCTAssertTrue(session.exercises[index].hasUndoneSets, context)
            }
        }
        XCTAssertEqual(session.doneSets, completed.count, context)
    }

    private func assertCodableRoundTrip(_ session: WorkoutSession, context: String) {
        do {
            let data = try JSONEncoder().encode(session)
            let decoded = try JSONDecoder().decode(WorkoutSession.self, from: data)
            XCTAssertEqual(decoded, session, "Codable round trip. \(context)")
        } catch {
            XCTFail("Codable round trip threw \(error). \(context)")
        }
    }
}
