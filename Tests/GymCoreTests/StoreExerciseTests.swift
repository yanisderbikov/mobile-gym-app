import XCTest
@testable import GymCore

/// The user's own exercises, analogs for the swap button and the "recent" list.
final class StoreExerciseTests: XCTestCase {
    // MARK: - Lookup

    func testBuiltInExercisesResolve() {
        let env = makeEnv()
        for id in [Ex.squat, Ex.legPress, Ex.rdl, Ex.bench, Ex.latPulldown, Ex.pullUp] {
            let exercise = env.store.exercise(id)
            XCTAssertEqual(exercise.id, id)
            XCTAssertFalse(exercise.isCustom, id)
            XCTAssertFalse(exercise.isArchived, id)
            XCTAssertFalse(exercise.name.isEmpty, id)
            XCTAssertTrue(env.store.allExercises.contains(exercise), id)
        }
    }

    func testBodyweightFlag() {
        let env = makeEnv()
        XCTAssertTrue(env.store.isBodyweight(Ex.pullUp))
        XCTAssertFalse(env.store.isBodyweight(Ex.squat))
        XCTAssertFalse(env.store.isBodyweight(Ex.latPulldown))
        XCTAssertFalse(env.store.isBodyweight("no-such-exercise"))

        let own = env.store.createCustomExercise(name: "Отжимания на кольцах", muscle: .chest, equipment: .bodyweight)
        XCTAssertEqual(own.map { env.store.isBodyweight($0.id) }, true)
    }

    func testUnknownExerciseResolvesToAPlaceholder() {
        let env = makeEnv()
        let unknown = env.store.exercise("deleted-long-ago")
        XCTAssertEqual(unknown.id, "deleted-long-ago")
        XCTAssertEqual(unknown.name, "Упражнение")
        XCTAssertTrue(unknown.isArchived)
        XCTAssertFalse(env.store.allExercises.contains { $0.id == "deleted-long-ago" })
        XCTAssertEqual(env.store.planSpecs(for: "deleted-long-ago"), specs(3, 0, 10))
    }

    // MARK: - Creating

    func testCreateCustomExerciseCleansTheName() throws {
        let env = makeEnv()

        let exercise = try XCTUnwrap(env.store.createCustomExercise(name: "  Жим   в \n хаммере  ", muscle: .chest, equipment: .machine))

        XCTAssertEqual(exercise.name, "Жим в хаммере")
        XCTAssertTrue(exercise.id.hasPrefix("custom-"))
        XCTAssertTrue(exercise.isCustom)
        XCTAssertFalse(exercise.isArchived)
        XCTAssertEqual(exercise.muscle, .chest)
        XCTAssertEqual(exercise.equipment, .machine)
        XCTAssertEqual(exercise.pattern, "")
        XCTAssertEqual(exercise.hint, [])
        XCTAssertEqual(env.store.customExercises, [exercise])
        XCTAssertEqual(env.store.exercise(exercise.id), exercise)
        XCTAssertEqual(env.store.allExercises.last, exercise)
        XCTAssertEqual(env.store.allExercises.count, ExerciseCatalog.builtIn.count + 1)
        XCTAssertEqual(env.persistence.state?.customExercises, [exercise])
        XCTAssertEqual(env.reloaded().exercise(exercise.id), exercise)
    }

    func testCreateCustomExerciseRejectsAnEmptyName() {
        let env = makeEnv()
        let saves = env.persistence.stateSaveCount
        XCTAssertNil(env.store.createCustomExercise(name: "", muscle: .chest, equipment: .machine))
        XCTAssertNil(env.store.createCustomExercise(name: " \n\t ", muscle: .chest, equipment: .machine))
        XCTAssertTrue(env.store.customExercises.isEmpty)
        XCTAssertEqual(env.persistence.stateSaveCount, saves)
    }

    func testCreateCustomExerciseDeduplicatesByName() throws {
        let env = makeEnv()
        let first = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))

        let sameCase = env.store.createCustomExercise(name: "Жим в хаммере", muscle: .back, equipment: .cable)
        let otherCase = env.store.createCustomExercise(name: "  ЖИМ В  ХАММЕРЕ ", muscle: .legs, equipment: .barbell)

        XCTAssertEqual(sameCase, first)
        XCTAssertEqual(otherCase, first, "Same name in another case is the same exercise")
        XCTAssertEqual(env.store.customExercises, [first], "The existing exercise is returned unchanged")
    }

    func testCustomExercisesGetDistinctIDs() throws {
        let env = makeEnv()
        let a = try XCTUnwrap(env.store.createCustomExercise(name: "Упражнение А", muscle: .core, equipment: .other))
        let b = try XCTUnwrap(env.store.createCustomExercise(name: "Упражнение Б", muscle: .core, equipment: .other))
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertNil(ExerciseCatalog.byID[a.id])
        XCTAssertEqual(env.store.customExercises.map(\.name), ["Упражнение А", "Упражнение Б"])
    }

    func testCreatingAnExerciseNamedLikeABuiltInReturnsTheBuiltIn() throws {
        let env = makeEnv()
        let builtIn = try XCTUnwrap(ExerciseCatalog.byID[Ex.latPulldown])

        let result = env.store.createCustomExercise(name: "  \(builtIn.name.uppercased()) ", muscle: .legs, equipment: .other)

        XCTAssertEqual(result, builtIn)
        XCTAssertTrue(env.store.customExercises.isEmpty)
    }

    func testCustomExerciseNameIsLimitedInLength() throws {
        let env = makeEnv()
        let long = String(repeating: "Тяга каната к поясу ", count: 8)

        let exercise = try XCTUnwrap(env.store.createCustomExercise(name: long, muscle: .back, equipment: .cable))

        XCTAssertLessThanOrEqual(exercise.name.count, Limits.maxNameLength)
        XCTAssertEqual(exercise.name, exercise.name.trimmingCharacters(in: .whitespaces), "No dangling space after the cut")
        XCTAssertEqual(env.store.createCustomExercise(name: long, muscle: .back, equipment: .cable), exercise, "The same long name is still a duplicate")
        XCTAssertEqual(env.store.customExercises.count, 1)
    }

    func testCustomExerciseBehavesLikeAnyOtherInWorkouts() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [own.id])
        XCTAssertEqual(env.store.planSpecs(for: own.id), specs(3, 0, 10))

        env.store.startSession(workoutID: workout.id)
        let exercise = try XCTUnwrap(env.store.activeSession?.exercises.first)
        env.store.updateSessionSet(exerciseID: exercise.id, setID: exercise.sets[0].id, weight: 55, reps: 9)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.planSpecs(for: own.id), specs(3, 55, 9))
        XCTAssertEqual(env.store.stats(for: own.id).bestWeight, 55)
        XCTAssertEqual(env.reloaded().planSpecs(for: own.id), specs(3, 55, 9))
    }

    // MARK: - Updating

    func testUpdateCustomExercise() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))

        env.store.updateCustomExercise(
            own.id,
            name: "  Жим   в хаммере сидя ",
            muscle: .shoulders,
            equipment: .other,
            hint: ["  Локти под кистями.  ", "", "   ", "Не отрывай спину.\n"]
        )

        let updated = env.store.exercise(own.id)
        XCTAssertEqual(updated.id, own.id)
        XCTAssertEqual(updated.name, "Жим в хаммере сидя")
        XCTAssertEqual(updated.muscle, .shoulders)
        XCTAssertEqual(updated.equipment, .other)
        XCTAssertEqual(updated.hint, ["Локти под кистями.", "Не отрывай спину."])
        XCTAssertTrue(updated.isCustom)
        XCTAssertEqual(env.persistence.state?.customExercises, [updated])
        XCTAssertEqual(env.reloaded().exercise(own.id), updated)
    }

    func testPartialUpdateKeepsOtherFields() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        env.store.updateCustomExercise(own.id, hint: ["Раз.", "Два."])

        env.store.updateCustomExercise(own.id, muscle: .triceps)

        let updated = env.store.exercise(own.id)
        XCTAssertEqual(updated.name, "Жим в хаммере")
        XCTAssertEqual(updated.muscle, .triceps)
        XCTAssertEqual(updated.equipment, .machine)
        XCTAssertEqual(updated.hint, ["Раз.", "Два."])

        env.store.updateCustomExercise(own.id, hint: [])
        XCTAssertEqual(env.store.exercise(own.id).hint, [])
    }

    func testUpdateIgnoresEmptyNamesAndForeignIDs() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        let builtIn = env.store.exercise(Ex.squat)

        env.store.updateCustomExercise(own.id, name: "   ")
        env.store.updateCustomExercise(Ex.squat, name: "Моё название", muscle: .core)
        env.store.updateCustomExercise("custom-unknown", name: "Нет такого")

        XCTAssertEqual(env.store.exercise(own.id).name, "Жим в хаммере")
        XCTAssertEqual(env.store.exercise(Ex.squat), builtIn, "Built-in exercises cannot be edited")
        XCTAssertEqual(env.store.customExercises.count, 1)
    }

    // MARK: - Archiving

    func testArchiveRemovesFromWorkoutsButHistoryStillResolvesTheName() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        let chest = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench, own.id])
        let other = env.store.createWorkout(name: "Ещё", exerciseIDs: [own.id])
        env.store.startSession(workoutID: chest.id)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()
        let plan = env.store.plan(for: own.id)

        env.store.archiveCustomExercise(own.id)

        XCTAssertEqual(env.store.workout(chest.id)?.exerciseIDs, [Ex.bench])
        XCTAssertEqual(env.store.workout(other.id)?.exerciseIDs, [], "Removed from every workout")
        XCTAssertFalse(env.store.allExercises.contains { $0.id == own.id }, "Hidden from the picker")
        XCTAssertEqual(env.store.exercise(own.id).name, "Жим в хаммере", "History can still show the name")
        XCTAssertTrue(env.store.exercise(own.id).isArchived)
        XCTAssertEqual(env.store.history.first?.exerciseIDs, [Ex.bench, own.id])
        XCTAssertEqual(env.store.stats(for: own.id).sessionsCount, 1)
        XCTAssertEqual(env.store.plan(for: own.id), plan)
        XCTAssertFalse(env.store.analogs(for: Ex.bench).contains { $0.id == own.id })

        let reloaded = env.reloaded()
        XCTAssertEqual(reloaded.exercise(own.id).name, "Жим в хаммере")
        XCTAssertTrue(reloaded.exercise(own.id).isArchived)
        XCTAssertEqual(reloaded.workouts, env.store.workouts)
        XCTAssertFalse(reloaded.allExercises.contains { $0.id == own.id })
    }

    func testArchiveDuringAWorkoutKeepsTheRunningSession() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        let chest = env.store.createWorkout(name: "Грудь", exerciseIDs: [own.id])
        env.store.startSession(workoutID: chest.id)
        env.store.complete(1, clock: env.clock)

        env.store.archiveCustomExercise(own.id)

        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [own.id])
        XCTAssertNotNil(env.store.finishSession())
        XCTAssertEqual(env.store.stats(for: own.id).sessionsCount, 1)
        XCTAssertEqual(env.store.exercise(own.id).name, "Жим в хаммере")
    }

    func testArchivingABuiltInOrUnknownExerciseDoesNothing() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let state = env.persistence.state

        env.store.archiveCustomExercise(Ex.squat)
        env.store.archiveCustomExercise("custom-unknown")

        XCTAssertEqual(env.store.workout(workout.id)?.exerciseIDs, [Ex.squat])
        XCTAssertEqual(env.persistence.state, state)
    }

    func testCreatingAnArchivedExerciseAgainRevivesItWithItsMemory() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        env.store.setPlan(own.id, count: 4, weight: 70, reps: 8)
        env.store.archiveCustomExercise(own.id)

        let revived = try XCTUnwrap(env.store.createCustomExercise(name: "жим в ХАММЕРЕ", muscle: .shoulders, equipment: .cable))

        XCTAssertEqual(revived.id, own.id, "The same exercise comes back, not a twin")
        XCTAssertFalse(revived.isArchived)
        XCTAssertEqual(revived.name, "Жим в хаммере")
        XCTAssertEqual(revived.muscle, .shoulders)
        XCTAssertEqual(revived.equipment, .cable)
        XCTAssertEqual(env.store.customExercises.count, 1)
        XCTAssertTrue(env.store.allExercises.contains { $0.id == own.id })
        XCTAssertEqual(env.store.planSpecs(for: own.id), specs(4, 70, 8))
        XCTAssertEqual(env.reloaded().exercise(own.id), revived)
    }

    // MARK: - Analogs

    func testAnalogsAreSamePatternFirstThenSameMuscle() {
        let env = makeEnv()
        env.store.createCustomExercise(name: "Гакк-присед у стены", muscle: .legs, equipment: .other)

        for id in [Ex.squat, Ex.legPress, Ex.rdl, Ex.bench, Ex.latPulldown, Ex.pullUp] {
            let source = env.store.exercise(id)
            let analogs = env.store.analogs(for: id)
            let others = env.store.allExercises.filter { $0.id != id }
            let samePattern = others.filter { $0.pattern == source.pattern }
            let sameMuscleOnly = others.filter { $0.muscle == source.muscle && $0.pattern != source.pattern }

            XCTAssertEqual(analogs, samePattern + sameMuscleOnly, id)
            XCTAssertFalse(analogs.contains { $0.id == id }, "\(id) is not its own analog")
            XCTAssertEqual(Set(analogs.map(\.id)).count, analogs.count, "\(id): repeated analog")
        }
    }

    func testKnownAnalogs() {
        let env = makeEnv()

        let forSquat = env.store.analogs(for: Ex.squat).map(\.id)
        let legPress = forSquat.firstIndex(of: Ex.legPress)
        let rdl = forSquat.firstIndex(of: Ex.rdl)
        XCTAssertNotNil(legPress, "Leg press replaces the squat (same movement)")
        XCTAssertNotNil(rdl, "Romanian deadlift is at least a same-muscle option")
        if let legPress, let rdl {
            XCTAssertLessThan(legPress, rdl, "Same movement pattern comes before same muscle")
        }
        XCTAssertFalse(forSquat.contains(Ex.bench))

        XCTAssertTrue(env.store.analogs(for: Ex.pullUp).contains { $0.id == Ex.latPulldown })
        XCTAssertTrue(env.store.analogs(for: Ex.latPulldown).contains { $0.id == Ex.pullUp })
    }

    func testCustomExercisesAreOfferedAfterSamePatternAnalogs() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Гакк-присед у стены", muscle: .legs, equipment: .other))

        let analogs = env.store.analogs(for: Ex.squat)
        let squatPattern = env.store.exercise(Ex.squat).pattern
        let ownIndex = try XCTUnwrap(analogs.firstIndex(of: own))
        let lastSamePattern = analogs.lastIndex { $0.pattern == squatPattern }

        XCTAssertNotNil(lastSamePattern)
        if let lastSamePattern {
            XCTAssertGreaterThan(ownIndex, lastSamePattern)
        }
    }

    func testAnalogsOfACustomExerciseUseTheMuscleGroup() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Гакк-присед у стены", muscle: .legs, equipment: .other))
        let twin = try XCTUnwrap(env.store.createCustomExercise(name: "Присед в смите", muscle: .legs, equipment: .machine))
        let chest = try XCTUnwrap(env.store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))

        let analogs = env.store.analogs(for: own.id)

        XCTAssertFalse(analogs.isEmpty)
        XCTAssertTrue(analogs.allSatisfy { $0.muscle == .legs }, "No pattern: only the muscle group counts")
        XCTAssertTrue(analogs.contains(twin), "Other custom exercises are not 'same pattern' just because both have none")
        XCTAssertFalse(analogs.contains(chest))
        XCTAssertFalse(analogs.contains(own))
        XCTAssertTrue(analogs.contains { $0.id == Ex.squat })
        XCTAssertEqual(Set(analogs.map(\.id)).count, analogs.count)
    }

    func testArchivedExercisesAreNotOfferedAsAnalogs() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Гакк-присед у стены", muscle: .legs, equipment: .other))
        XCTAssertTrue(env.store.analogs(for: Ex.squat).contains(own))

        env.store.archiveCustomExercise(own.id)

        XCTAssertFalse(env.store.analogs(for: Ex.squat).contains { $0.id == own.id })
    }

    // MARK: - Recent exercises

    func testRecentExerciseIDsAreNewestFirstWithoutDuplicates() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let older = finishedSession(start: start, done: [(Ex.squat, specs(3, 100, 5)), (Ex.legPress, specs(3, 140, 12))])
        let newer = finishedSession(
            start: start.addingTimeInterval(86_400),
            exercises: [
                (id: Ex.bench, done: specs(3, 60, 8), undone: []),
                (id: Ex.squat, done: specs(1, 100, 5), undone: specs(2, 100, 5)),
                (id: Ex.rdl, done: [], undone: specs(3, 60, 10)),
            ]
        )
        // Stored oldest first on purpose: the store must order the history itself.
        let env = makeEnv(persistence: MemoryPersistence(history: [older, newer]))

        XCTAssertEqual(env.store.recentExerciseIDs(), [Ex.bench, Ex.squat, Ex.legPress], "RDL was planned but never performed")
        XCTAssertEqual(env.store.recentExerciseIDs(limit: 2), [Ex.bench, Ex.squat])
        XCTAssertEqual(env.store.recentExerciseIDs(limit: 1), [Ex.bench])
        XCTAssertEqual(env.store.recentExerciseIDs(limit: 0), [])
        XCTAssertEqual(env.store.recentExerciseIDs(limit: 100), [Ex.bench, Ex.squat, Ex.legPress])
        XCTAssertEqual(env.store.performedExerciseIDs(), [Ex.bench, Ex.squat, Ex.legPress])
    }

    func testRecentExerciseIDsAreEmptyWithoutHistory() {
        let env = makeEnv()
        env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        XCTAssertEqual(env.store.recentExerciseIDs(), [])
        XCTAssertEqual(env.store.performedExerciseIDs(), [])
    }

    func testRecentExerciseIDsFollowFinishedWorkouts() {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        let back = env.store.createWorkout(name: "Спина", exerciseIDs: [Ex.pullUp])

        env.store.startSession(workoutID: legs.id)
        env.store.complete(4, clock: env.clock)   // squat ×3, leg press ×1
        env.store.finishSession()
        XCTAssertEqual(env.store.recentExerciseIDs(), [Ex.squat, Ex.legPress])

        env.clock.advance(86_400)
        env.store.startSession(workoutID: back.id)
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()
        XCTAssertEqual(env.store.recentExerciseIDs(), [Ex.pullUp, Ex.squat, Ex.legPress])
    }
}
