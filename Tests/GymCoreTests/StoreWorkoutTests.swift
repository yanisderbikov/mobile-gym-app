import XCTest
@testable import GymCore

/// Profile, workout templates and remembered exercise plans.
final class StoreWorkoutTests: XCTestCase {
    // MARK: - Profile and onboarding

    func testFreshStoreIsEmptyAndWritesNothing() {
        let env = makeEnv(onboarded: false)
        let store = env.store

        XCTAssertFalse(store.isOnboarded)
        XCTAssertNil(store.profile)
        XCTAssertTrue(store.workouts.isEmpty)
        XCTAssertTrue(store.plans.isEmpty)
        XCTAssertTrue(store.history.isEmpty)
        XCTAssertTrue(store.customExercises.isEmpty)
        XCTAssertNil(store.activeSession)
        XCTAssertEqual(env.persistence.stateSaveCount, 0)
        XCTAssertEqual(env.persistence.historySaveCount, 0)
    }

    func testCompleteOnboardingPersistsTheProfile() {
        let env = makeEnv(onboarded: false)
        let profile = UserProfile(gender: .female, weightKg: 58.5, heightCm: 166, healthSyncEnabled: true)

        env.store.completeOnboarding(profile)

        XCTAssertTrue(env.store.isOnboarded)
        XCTAssertEqual(env.store.profile, profile)
        XCTAssertEqual(env.persistence.state?.profile, profile)
        XCTAssertEqual(env.reloaded().profile, profile)
    }

    func testOnboardingWithSkippedBodyMetrics() {
        let env = makeEnv(onboarded: false)
        env.store.completeOnboarding(UserProfile(gender: .male))

        let reloaded = env.reloaded()
        XCTAssertTrue(reloaded.isOnboarded)
        XCTAssertEqual(reloaded.profile?.gender, .male)
        XCTAssertNil(reloaded.profile?.weightKg)
        XCTAssertNil(reloaded.profile?.heightCm)
        XCTAssertEqual(reloaded.profile?.healthSyncEnabled, false)
    }

    func testUpdateProfilePersistsEveryField() {
        let env = makeEnv()
        env.store.updateProfile {
            $0.gender = .female
            $0.weightKg = 61.2
            $0.heightCm = nil
            $0.healthSyncEnabled = true
        }

        let expected = UserProfile(gender: .female, weightKg: 61.2, heightCm: nil, healthSyncEnabled: true)
        XCTAssertEqual(env.store.profile, expected)
        XCTAssertEqual(env.persistence.state?.profile, expected)
        XCTAssertEqual(env.reloaded().profile, expected)
    }

    func testUpdateProfileWithoutChangesDoesNotSave() {
        let env = makeEnv()
        let saves = env.persistence.stateSaveCount
        env.store.updateProfile { $0.weightKg = 80 }
        XCTAssertEqual(env.persistence.stateSaveCount, saves)
    }

    func testUpdateProfileBeforeOnboardingIsIgnored() {
        let env = makeEnv(onboarded: false)
        var called = false
        env.store.updateProfile {
            called = true
            $0.weightKg = 70
        }
        XCTAssertFalse(called)
        XCTAssertNil(env.store.profile)
        XCTAssertEqual(env.persistence.stateSaveCount, 0)
    }

    func testProfileDecodesWithoutNewerKeys() throws {
        let profile = try JSONDecoder().decode(UserProfile.self, from: Data(#"{"gender": "female"}"#.utf8))
        XCTAssertEqual(profile, UserProfile(gender: .female, weightKg: nil, heightCm: nil, healthSyncEnabled: false))
    }

    // MARK: - Creating workouts

    func testCreateWorkoutCleansTheNameAndDeduplicatesExercises() {
        let env = makeEnv()
        env.clock.advance(100)

        let workout = env.store.createWorkout(name: "  Тренировка \n  ног  ", exerciseIDs: [Ex.squat, Ex.legPress, Ex.squat, Ex.rdl, Ex.legPress])

        XCTAssertEqual(workout.name, "Тренировка ног")
        XCTAssertEqual(workout.exerciseIDs, [Ex.squat, Ex.legPress, Ex.rdl])
        XCTAssertEqual(Set(workout.entries.map(\.id)).count, 3)
        XCTAssertEqual(workout.createdAt, env.clock.now)
        XCTAssertNil(workout.lastPerformedAt)
        XCTAssertEqual(env.store.workouts, [workout])
        XCTAssertEqual(env.store.workout(workout.id), workout)
        XCTAssertEqual(env.persistence.state?.workouts, [workout])
    }

    func testCreateWorkoutWithAnEmptyNameGetsADefaultName() {
        let env = makeEnv()
        XCTAssertEqual(env.store.createWorkout(name: "").name, "Тренировка 1")
        XCTAssertEqual(env.store.createWorkout(name: "  \n ").name, "Тренировка 2")
        XCTAssertEqual(env.store.defaultWorkoutName(), "Тренировка 3")
    }

    func testDefaultWorkoutNameSkipsNamesThatAreTaken() {
        let env = makeEnv()
        XCTAssertEqual(env.store.defaultWorkoutName(), "Тренировка 1")

        env.store.createWorkout(name: "тренировка 2")   // a different case still counts as taken
        XCTAssertEqual(env.store.defaultWorkoutName(), "Тренировка 3")

        env.store.createWorkout(name: "ТРЕНИРОВКА 3")
        env.store.createWorkout(name: "Тренировка 4")
        XCTAssertEqual(env.store.defaultWorkoutName(), "Тренировка 5")
        XCTAssertEqual(env.store.createWorkout(name: "").name, "Тренировка 5")
    }

    func testDefaultNamesStayUniqueAfterDeletingAWorkout() {
        let env = makeEnv()
        let first = env.store.createWorkout(name: "")
        env.store.createWorkout(name: "")
        env.store.deleteWorkout(first.id)

        let third = env.store.createWorkout(name: "")

        XCTAssertEqual(Set(env.store.workouts.map(\.name)).count, 2, "Two workouts must not share a default name")
        XCTAssertEqual(third.name, "Тренировка 3")
    }

    func testWorkoutNameIsLimitedInLength() {
        let env = makeEnv()
        let long = String(repeating: "Очень длинное название ", count: 10)
        let workout = env.store.createWorkout(name: long)
        XCTAssertLessThanOrEqual(workout.name.count, Limits.maxNameLength)
        XCTAssertEqual(workout.name, workout.name.trimmingCharacters(in: .whitespaces), "No dangling space after the cut")
        XCTAssertTrue(long.hasPrefix(workout.name))
    }

    func testCreateWorkoutGivesNewExercisesTheDefaultPlan() {
        let env = makeEnv()
        env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.pullUp])

        for id in [Ex.squat, Ex.pullUp] {
            XCTAssertTrue(env.store.hasPlan(for: id))
            XCTAssertEqual(env.store.planSpecs(for: id), specs(3, 0, 10))
            XCTAssertEqual(Set(env.store.plan(for: id).map(\.id)).count, 3)
        }
        XCTAssertEqual(AppStore.defaultPlanSpecs, specs(3, 0, 10))
        XCTAssertEqual(env.persistence.state?.plans[Ex.squat]?.map(\.spec), specs(3, 0, 10))
    }

    func testCreateWorkoutKeepsAnExistingPlan() {
        let env = makeEnv()
        env.store.setPlan(Ex.squat, count: 5, weight: 100, reps: 5)
        let plan = env.store.plan(for: Ex.squat)

        env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])

        XCTAssertEqual(env.store.plan(for: Ex.squat), plan)
    }

    func testCreateEmptyWorkout() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Пустая")
        XCTAssertTrue(workout.entries.isEmpty)
        XCTAssertTrue(env.store.plans.isEmpty)
    }

    // MARK: - Rename, duplicate, delete, move

    func testRenameWorkout() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])

        env.store.renameWorkout(workout.id, to: "  День   ног ")
        XCTAssertEqual(env.store.workout(workout.id)?.name, "День ног")
        XCTAssertEqual(env.persistence.state?.workouts.first?.name, "День ног")

        env.store.renameWorkout(workout.id, to: "   ")
        XCTAssertEqual(env.store.workout(workout.id)?.name, "День ног", "An empty name is ignored")

        env.store.renameWorkout(UUID(), to: "Нет такой")
        XCTAssertEqual(env.store.workouts.map(\.name), ["День ног"])
        XCTAssertEqual(env.store.workout(workout.id)?.entries, workout.entries)
    }

    func testDuplicateWorkoutCopiesExercisesRightAfterTheSource() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        let back = env.store.createWorkout(name: "Спина", exerciseIDs: [Ex.pullUp])
        env.clock.advance(500)

        let copy = try XCTUnwrap(env.store.duplicateWorkout(legs.id))

        XCTAssertEqual(env.store.workouts.map(\.id), [legs.id, copy.id, back.id])
        XCTAssertEqual(copy.name, "Ноги (копия)")
        XCTAssertNotEqual(copy.id, legs.id)
        XCTAssertEqual(copy.exerciseIDs, legs.exerciseIDs)
        XCTAssertTrue(Set(copy.entries.map(\.id)).isDisjoint(with: legs.entries.map(\.id)), "Entries of the copy are independent")
        XCTAssertEqual(copy.createdAt, env.clock.now)
        XCTAssertNil(copy.lastPerformedAt)
        XCTAssertEqual(env.persistence.state?.workouts.map(\.id), [legs.id, copy.id, back.id])

        // Editing the copy does not touch the source.
        env.store.addExercises([Ex.rdl], toWorkout: copy.id)
        XCTAssertEqual(env.store.workout(legs.id)?.exerciseIDs, [Ex.squat, Ex.legPress])
        XCTAssertEqual(env.store.workout(copy.id)?.exerciseIDs, [Ex.squat, Ex.legPress, Ex.rdl])
    }

    func testDuplicateDoesNotInheritLastPerformedDate() throws {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.startSession(workoutID: legs.id)
        env.store.complete(1, clock: env.clock)
        env.store.finishSession()
        XCTAssertNotNil(env.store.workout(legs.id)?.lastPerformedAt)

        let copy = try XCTUnwrap(env.store.duplicateWorkout(legs.id))
        XCTAssertNil(copy.lastPerformedAt)
    }

    func testDuplicateOfALongNameKeepsTheCopyMark() throws {
        let env = makeEnv()
        let name = String(repeating: "я", count: Limits.maxNameLength)
        let source = env.store.createWorkout(name: name)

        let copy = try XCTUnwrap(env.store.duplicateWorkout(source.id))

        XCTAssertLessThanOrEqual(copy.name.count, Limits.maxNameLength)
        XCTAssertTrue(copy.name.hasSuffix("(копия)"), "The copy must be distinguishable from the source: \(copy.name)")
        XCTAssertNotEqual(copy.name, source.name)
    }

    func testDuplicateOfAnUnknownWorkoutFails() {
        let env = makeEnv()
        env.store.createWorkout(name: "Ноги")
        XCTAssertNil(env.store.duplicateWorkout(UUID()))
        XCTAssertEqual(env.store.workouts.count, 1)
    }

    func testDeleteWorkoutKeepsPlansAndHistory() {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let back = env.store.createWorkout(name: "Спина", exerciseIDs: [Ex.pullUp])
        env.store.setPlan(Ex.squat, count: 4, weight: 100, reps: 5)
        env.store.startSession(workoutID: legs.id)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()

        env.store.deleteWorkout(legs.id)

        XCTAssertEqual(env.store.workouts.map(\.id), [back.id])
        XCTAssertNil(env.store.workout(legs.id))
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 100, 5), "The exercise remembers its weights without the workout")
        XCTAssertEqual(env.store.history.count, 1)
        XCTAssertEqual(env.store.history.first?.workoutID, legs.id)
        XCTAssertEqual(env.store.history.first?.title, "Ноги")
        XCTAssertFalse(env.store.stats(for: Ex.squat).isEmpty)
        XCTAssertEqual(env.persistence.state?.workouts.map(\.id), [back.id])

        env.store.deleteWorkout(UUID())
        XCTAssertEqual(env.store.workouts.count, 1)
    }

    func testMoveWorkouts() {
        let env = makeEnv()
        let a = env.store.createWorkout(name: "A")
        let b = env.store.createWorkout(name: "B")
        let c = env.store.createWorkout(name: "C")

        env.store.moveWorkouts(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(env.store.workouts.map(\.id), [b.id, c.id, a.id])

        env.store.moveWorkouts(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(env.store.workouts.map(\.id), [a.id, b.id, c.id])
        XCTAssertEqual(env.persistence.state?.workouts.map(\.id), [a.id, b.id, c.id])
        XCTAssertEqual(env.reloaded().workouts.map(\.id), [a.id, b.id, c.id])
    }

    // MARK: - Exercises of a workout

    func testAddExercisesSkipsDuplicatesAndCreatesDefaultPlans() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        env.store.setPlan(Ex.squat, count: 4, weight: 100, reps: 5)
        let squatEntry = env.store.workouts[0].entries[0]

        env.store.addExercises([Ex.squat, Ex.bench, Ex.bench, Ex.pullUp], toWorkout: workout.id)

        let updated = env.store.workouts[0]
        XCTAssertEqual(updated.exerciseIDs, [Ex.squat, Ex.bench, Ex.pullUp])
        XCTAssertEqual(updated.entries[0], squatEntry, "The existing entry is untouched")
        XCTAssertEqual(Set(updated.entries.map(\.id)).count, 3)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 0, 10))
        XCTAssertEqual(env.store.planSpecs(for: Ex.pullUp), specs(3, 0, 10))
        XCTAssertTrue(env.store.hasPlan(for: Ex.bench))
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 100, 5), "A remembered plan is not reset")
        XCTAssertEqual(env.persistence.state?.workouts.first?.exerciseIDs, [Ex.squat, Ex.bench, Ex.pullUp])
    }

    func testAddedExerciseComesWithItsRememberedPlan() {
        let env = makeEnv()
        env.store.setPlan(Ex.bench, count: 5, weight: 62.5, reps: 6)
        let workout = env.store.createWorkout(name: "Грудь")

        env.store.addExercises([Ex.bench], toWorkout: workout.id)

        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(5, 62.5, 6))
    }

    func testAddExercisesToAnUnknownWorkoutDoesNothing() {
        let env = makeEnv()
        env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let state = env.persistence.state

        env.store.addExercises([Ex.bench], toWorkout: UUID())

        XCTAssertEqual(env.persistence.state, state)
        XCTAssertFalse(env.store.hasPlan(for: Ex.bench))
    }

    func testRemoveEntry() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress, Ex.rdl])

        env.store.removeEntry(workout.entries[1].id, fromWorkout: workout.id)
        XCTAssertEqual(env.store.workouts[0].exerciseIDs, [Ex.squat, Ex.rdl])
        XCTAssertTrue(env.store.hasPlan(for: Ex.legPress), "Removing from a workout does not forget the exercise")

        env.store.removeEntry(UUID(), fromWorkout: workout.id)
        env.store.removeEntry(workout.entries[0].id, fromWorkout: UUID())
        XCTAssertEqual(env.store.workouts[0].exerciseIDs, [Ex.squat, Ex.rdl])
        XCTAssertEqual(env.persistence.state?.workouts.first?.exerciseIDs, [Ex.squat, Ex.rdl])
    }

    func testRemoveEntriesAtOffsets() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress, Ex.rdl, Ex.bench])

        env.store.removeEntries(atOffsets: IndexSet([0, 2]), fromWorkout: workout.id)
        XCTAssertEqual(env.store.workouts[0].exerciseIDs, [Ex.legPress, Ex.bench])

        env.store.removeEntries(atOffsets: IndexSet([1, 7]), fromWorkout: workout.id)
        XCTAssertEqual(env.store.workouts[0].exerciseIDs, [Ex.legPress], "Out-of-range offsets are ignored")

        env.store.removeEntries(atOffsets: IndexSet(integer: 0), fromWorkout: workout.id)
        XCTAssertTrue(env.store.workouts[0].entries.isEmpty)
        XCTAssertEqual(env.persistence.state?.workouts.first?.entries, [])
    }

    func testMoveEntriesReordersTheExerciseCards() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress, Ex.rdl])
        let entries = workout.entries

        env.store.moveEntries(inWorkout: workout.id, fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(env.store.workouts[0].entries.map(\.id), [entries[2].id, entries[0].id, entries[1].id], "Entries keep their identity when dragged")

        env.store.moveEntries(inWorkout: workout.id, fromOffsets: IndexSet(integer: 0), toOffset: 2)
        XCTAssertEqual(env.store.workouts[0].exerciseIDs, [Ex.squat, Ex.rdl, Ex.legPress])
        XCTAssertEqual(env.reloaded().workouts[0].exerciseIDs, [Ex.squat, Ex.rdl, Ex.legPress])

        env.store.moveEntries(inWorkout: UUID(), fromOffsets: IndexSet(integer: 0), toOffset: 2)
        XCTAssertEqual(env.store.workouts[0].exerciseIDs, [Ex.squat, Ex.rdl, Ex.legPress])
    }

    func testTheNewOrderIsUsedByTheNextSession() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress, Ex.rdl])
        env.store.moveEntries(inWorkout: workout.id, fromOffsets: IndexSet(integer: 2), toOffset: 0)

        XCTAssertTrue(env.store.startSession(workoutID: workout.id))
        XCTAssertEqual(env.store.activeSession?.exerciseIDs, [Ex.rdl, Ex.squat, Ex.legPress])
    }

    func testReplaceEntryKeepsThePlaceAndCreatesAPlan() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress, Ex.rdl])
        let entry = workout.entries[1]

        env.store.replaceEntry(entry.id, inWorkout: workout.id, with: Ex.bench)

        XCTAssertEqual(env.store.workouts[0].exerciseIDs, [Ex.squat, Ex.bench, Ex.rdl])
        XCTAssertEqual(env.store.workouts[0].entries[1].id, entry.id)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 0, 10))
        XCTAssertTrue(env.store.hasPlan(for: Ex.bench))
        XCTAssertTrue(env.store.hasPlan(for: Ex.legPress), "The replaced exercise keeps its remembered plan")
        XCTAssertEqual(env.persistence.state?.workouts.first?.exerciseIDs, [Ex.squat, Ex.bench, Ex.rdl])
    }

    func testReplaceEntryWithAnExerciseAlreadyInTheWorkoutDropsTheEntry() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress, Ex.rdl])

        env.store.replaceEntry(workout.entries[0].id, inWorkout: workout.id, with: Ex.rdl)

        XCTAssertEqual(env.store.workouts[0].exerciseIDs, [Ex.legPress, Ex.rdl], "An exercise never appears twice in a workout")
    }

    func testReplaceEntryWithItselfAndWithUnknownIDsChangesNothing() {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])

        env.store.replaceEntry(workout.entries[0].id, inWorkout: workout.id, with: Ex.squat)
        env.store.replaceEntry(UUID(), inWorkout: workout.id, with: Ex.bench)
        env.store.replaceEntry(workout.entries[0].id, inWorkout: UUID(), with: Ex.bench)

        XCTAssertEqual(env.store.workouts[0].entries, workout.entries)
        XCTAssertFalse(env.store.hasPlan(for: Ex.bench))
    }

    // MARK: - Plans

    func testExerciseWithoutAPlanShowsTheDefaultWithoutStoringIt() {
        let env = makeEnv()
        let saves = env.persistence.stateSaveCount

        XCTAssertFalse(env.store.hasPlan(for: Ex.bench))
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 0, 10))
        XCTAssertEqual(env.store.plan(for: Ex.bench).map(\.id), env.store.plan(for: Ex.bench).map(\.id), "Stable ids for the editor")
        XCTAssertEqual(Set(env.store.plan(for: Ex.bench).map(\.id)).count, 3)
        XCTAssertTrue(env.store.plans.isEmpty, "Looking at a plan does not create it")
        XCTAssertEqual(env.persistence.stateSaveCount, saves)
    }

    func testUpdatePlanSetCarriesStraightSetsAlong() {
        let env = makeEnv()
        env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let ids = env.store.plan(for: Ex.squat).map(\.id)

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: ids[0], weight: 40)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(3, 40, 10))

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: ids[1], reps: 8)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(40, 10), spec(40, 8), spec(40, 8)])

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: ids[0], weight: 45)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(45, 10), spec(45, 8), spec(45, 8)], "Weight follows, reps stay")

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: ids[2], weight: 50, reps: 6)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(45, 10), spec(45, 8), spec(50, 6)], "The last set changes alone")

        XCTAssertEqual(env.store.plan(for: Ex.squat).map(\.id), ids, "Planned sets keep their identity")
        XCTAssertEqual(env.persistence.state?.plans[Ex.squat]?.map(\.spec), [spec(45, 10), spec(45, 8), spec(50, 6)])
    }

    func testUpdatePlanSetSkipsSetsWithADifferentOldValue() {
        let env = makeEnv()
        env.store.setPlan(Ex.squat, to: [spec(40, 10), spec(45, 10), spec(40, 8)])
        let ids = env.store.plan(for: Ex.squat).map(\.id)

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: ids[0], weight: 50, reps: 12)

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(50, 12), spec(45, 12), spec(50, 8)])
    }

    func testUpdatePlanSetClampsValues() {
        let env = makeEnv()
        env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        let id = env.store.plan(for: Ex.squat)[2].id

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: id, weight: 100_000, reps: 0)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat)[2], spec(Limits.maxWeight, 1))

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: id, weight: -1, reps: 100_000)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat)[2], spec(0, Limits.maxReps))

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: id, weight: .nan)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat)[2].weight, 0)
    }

    func testEditingAnExerciseThatNeverHadAPlanWorks() {
        let env = makeEnv()
        let first = env.store.plan(for: Ex.bench)[0]

        env.store.updatePlanSet(exerciseID: Ex.bench, setID: first.id, weight: 60, reps: 8)

        XCTAssertTrue(env.store.hasPlan(for: Ex.bench))
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 60, 8))
        XCTAssertEqual(env.reloaded().planSpecs(for: Ex.bench), specs(3, 60, 8))

        // A second never-planned exercise is edited independently.
        let other = env.store.plan(for: Ex.latPulldown)[1]
        env.store.updatePlanSet(exerciseID: Ex.latPulldown, setID: other.id, weight: 45)
        XCTAssertEqual(env.store.planSpecs(for: Ex.latPulldown), [spec(0, 10), spec(45, 10), spec(45, 10)])
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 60, 8))
    }

    func testPlanEditsThatChangeNothingAreNotStored() {
        let env = makeEnv()
        let saves = env.persistence.stateSaveCount
        let first = env.store.plan(for: Ex.bench)[0]

        env.store.updatePlanSet(exerciseID: Ex.bench, setID: first.id, weight: 0, reps: 10)   // same values
        env.store.updatePlanSet(exerciseID: Ex.bench, setID: UUID(), weight: 50)              // unknown set
        env.store.removePlanSet(exerciseID: Ex.bench, setID: UUID())                          // unknown set
        env.store.updatePlanSet(exerciseID: Ex.bench, setID: first.id)                        // nothing to change

        XCTAssertFalse(env.store.hasPlan(for: Ex.bench), "The exercise was not really edited")
        XCTAssertTrue(env.store.plans.isEmpty)
        XCTAssertEqual(env.persistence.stateSaveCount, saves)
        XCTAssertEqual(env.reloaded().plans, env.store.plans)
    }

    func testAddPlanSetCopiesTheLastSetUpToTheLimit() {
        let env = makeEnv()
        env.store.setPlan(Ex.squat, to: [spec(100, 5), spec(110, 3)])

        env.store.addPlanSet(exerciseID: Ex.squat)
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(100, 5), spec(110, 3), spec(110, 3)])
        XCTAssertEqual(Set(env.store.plan(for: Ex.squat).map(\.id)).count, 3)
        XCTAssertEqual(env.persistence.state?.plans[Ex.squat]?.count, 3)

        for _ in 0..<40 {
            env.store.addPlanSet(exerciseID: Ex.squat)
        }
        XCTAssertEqual(env.store.plan(for: Ex.squat).count, Limits.maxSetsPerExercise)
        XCTAssertEqual(Set(env.store.plan(for: Ex.squat).map(\.id)).count, Limits.maxSetsPerExercise)
    }

    func testAddPlanSetOnAnExerciseWithoutAPlan() {
        let env = makeEnv()
        env.store.addPlanSet(exerciseID: Ex.bench)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(4, 0, 10))
        XCTAssertTrue(env.store.hasPlan(for: Ex.bench))
        XCTAssertEqual(env.reloaded().planSpecs(for: Ex.bench), specs(4, 0, 10))
    }

    func testRemovePlanSetKeepsAtLeastOneSet() {
        let env = makeEnv()
        env.store.setPlan(Ex.squat, to: [spec(100, 5), spec(110, 3), spec(120, 1)])
        let ids = env.store.plan(for: Ex.squat).map(\.id)

        env.store.removePlanSet(exerciseID: Ex.squat, setID: ids[1])
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(100, 5), spec(120, 1)])

        env.store.removePlanSet(exerciseID: Ex.squat, setID: UUID())
        XCTAssertEqual(env.store.plan(for: Ex.squat).count, 2)

        env.store.removePlanSet(exerciseID: Ex.squat, setID: ids[0])
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(120, 1)])

        env.store.removePlanSet(exerciseID: Ex.squat, setID: ids[2])
        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), [spec(120, 1)], "The last set cannot be removed")
        XCTAssertEqual(env.persistence.state?.plans[Ex.squat]?.map(\.spec), [spec(120, 1)])
    }

    func testRemovePlanSetOnAnExerciseWithoutAPlan() {
        let env = makeEnv()
        let last = env.store.plan(for: Ex.bench)[2]
        env.store.removePlanSet(exerciseID: Ex.bench, setID: last.id)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(2, 0, 10))
        XCTAssertEqual(env.reloaded().planSpecs(for: Ex.bench), specs(2, 0, 10))
    }

    func testPlansOfDifferentExercisesAreIndependent() {
        let env = makeEnv()
        env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        let squatSet = env.store.plan(for: Ex.squat)[0]

        env.store.updatePlanSet(exerciseID: Ex.squat, setID: squatSet.id, weight: 100)
        env.store.addPlanSet(exerciseID: Ex.squat)
        // A set id of another exercise must not be found.
        env.store.updatePlanSet(exerciseID: Ex.legPress, setID: squatSet.id, weight: 999)
        env.store.removePlanSet(exerciseID: Ex.legPress, setID: squatSet.id)

        XCTAssertEqual(env.store.planSpecs(for: Ex.squat), specs(4, 100, 10))
        XCTAssertEqual(env.store.planSpecs(for: Ex.legPress), specs(3, 0, 10))
    }

    func testThePlanIsSharedByEveryWorkoutThatContainsTheExercise() {
        let env = makeEnv()
        let legs = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        let fullBody = env.store.createWorkout(name: "Всё тело", exerciseIDs: [Ex.bench, Ex.squat])
        env.store.setPlan(Ex.squat, to: [spec(80, 8), spec(90, 6), spec(100, 4), spec(100, 4)])

        XCTAssertTrue(env.store.startSession(workoutID: fullBody.id))
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), [spec(80, 8), spec(90, 6), spec(100, 4), spec(100, 4)])
        env.store.discardSession()

        XCTAssertTrue(env.store.startSession(workoutID: legs.id))
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), [spec(80, 8), spec(90, 6), spec(100, 4), spec(100, 4)])
    }
}
