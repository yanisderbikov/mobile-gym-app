import XCTest
@testable import GymCore

/// "До отказа", "на каждую ногу" and "комплекс".
final class RecordingTests: XCTestCase {
    private let lunge = "dumbbell-lunge"
    private let abs = "abs-complex"

    private func failure(_ weight: Double, _ reps: Int = 0) -> SetSpec { SetSpec(weight: weight, reps: reps, toFailure: true) }

    private func card(_ store: AppStore, _ index: Int = 0) throws -> SessionExercise {
        try XCTUnwrap(store.activeSession?.exercises[index])
    }

    // MARK: To failure

    func testThePlanTakesASetToFailureAndGivesTheNumberBack() {
        let env = makeEnv()
        env.store.setPlan(Ex.bench, count: 3, weight: 60, reps: 8)
        let last = env.store.plan(for: Ex.bench)[2].id

        env.store.updatePlanSet(exerciseID: Ex.bench, setID: last, toFailure: true)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(2, 60, 8) + [failure(60)])
        XCTAssertEqual(env.reloaded().planSpecs(for: Ex.bench), specs(2, 60, 8) + [failure(60)])

        env.store.updatePlanSet(exerciseID: Ex.bench, setID: last, toFailure: false)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 60, 8), "The old number comes back")
    }

    func testAllSetsAtOnceAndATypedNumberIsAGoalAgain() {
        let env = makeEnv()
        env.store.setPlan(Ex.bench, count: 3, weight: 60, reps: 8)
        env.store.setPlanToFailure(true, exerciseID: Ex.bench)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), [SetSpec](repeating: failure(60), count: 3))

        env.store.addPlanSet(exerciseID: Ex.bench)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench).last, failure(60), "A new set copies the last one")

        let plan = env.store.plan(for: Ex.bench)
        env.store.updatePlanSet(exerciseID: Ex.bench, setID: plan[3].id, reps: 12)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench).last, spec(60, 12))
        env.store.updatePlanSet(exerciseID: Ex.bench, setID: plan[0].id, weight: 65)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench).map(\.toFailure), [true, true, true, false], "The weight does not touch it")
    }

    func testAWorkoutRecordsWhatCameOutAndTheGoalStaysOpen() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.store.setPlan(Ex.bench, count: 3, weight: 60, reps: 8)
        env.store.setPlanToFailure(true, exerciseID: Ex.bench)
        env.store.startSession(workoutID: workout.id)

        let first = try card(env.store)
        env.store.updateSessionSet(exerciseID: first.id, setID: first.sets[0].id, reps: 14)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), [failure(60, 14), failure(60), failure(60)], "A result is of one set only")
        env.store.updateSessionSet(exerciseID: first.id, setID: first.sets[0].id, weight: 62.5)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()

        XCTAssertEqual(env.store.stats(for: Ex.bench).last?.sets, [failure(62.5, 14), failure(62.5), failure(62.5)])
        XCTAssertEqual(env.store.stats(for: Ex.bench).bestReps, 14)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), [SetSpec](repeating: failure(62.5), count: 3))
        let plan = env.store.plan(for: Ex.bench)
        env.store.updatePlanSet(exerciseID: Ex.bench, setID: plan[0].id, toFailure: false)
        XCTAssertEqual(env.store.planSpecs(for: Ex.bench), specs(3, 62.5, 8), "The number from before is still known")
    }

    func testSwitchingDuringTheWorkout() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.store.setPlan(Ex.bench, count: 3, weight: 60, reps: 8)
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        let id = try card(env.store).id

        env.store.setSessionToFailure(true, exerciseID: id)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), [spec(60, 8), failure(60), failure(60)], "What is done stays")
        env.store.setSessionToFailure(false, exerciseID: id)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(3, 60, 8))

        // A set that is already done keeps its count when it is marked afterwards.
        env.store.updateSessionSet(exerciseID: id, setID: try card(env.store).sets[0].id, toFailure: true)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), [failure(60, 8)] + specs(2, 60, 8))
    }

    // MARK: Each side

    func testLungesAreCountedForEachLegAndTheVolumeForBoth() throws {
        let env = makeEnv()
        XCTAssertTrue(env.store.options(for: lunge).perSide)
        XCTAssertFalse(env.store.options(for: Ex.squat).perSide)
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [lunge])
        env.store.setPlan(lunge, count: 2, weight: 20, reps: 10)
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        let summary = try XCTUnwrap(env.store.finishSession())

        XCTAssertEqual(summary.totalReps, 40)
        XCTAssertEqual(summary.volumeKg, 800)
        XCTAssertEqual(Fmt.planSummary(env.store.planSpecs(for: lunge), env.store.style(for: lunge)), "20 кг × 10 на каждую ногу · 2 подхода")

        env.store.setPerSide(false, for: lunge)
        XCTAssertFalse(env.reloaded().options(for: lunge).perSide)
        XCTAssertEqual(env.store.summary(for: env.store.history[0]).totalReps, 40, "The history is not rewritten")
    }

    func testTheSwitchReachesTheRunningWorkout() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.legPress])
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        env.store.setPerSide(true, for: Ex.legPress)
        XCTAssertTrue(try card(env.store).options.perSide)
        XCTAssertEqual(try card(env.store).doneCount, 1)
    }

    // MARK: Complex

    func testAComplexIsOneMarkAndTheSetsAreKeptForLater() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Пресс", exerciseIDs: ["crunch", Ex.squat])
        env.store.setPlan("crunch", count: 4, weight: 5, reps: 20)
        env.store.setComplex(true, for: "crunch")
        env.store.startSession(workoutID: workout.id)

        let complex = try card(env.store)
        XCTAssertEqual(complex.sets.count, 1)
        env.store.addSessionSet(exerciseID: complex.id)
        env.store.updateSessionSet(exerciseID: complex.id, setID: complex.sets[0].id, weight: 50, reps: 5, toFailure: true)
        XCTAssertEqual(try card(env.store), complex, "Nothing to edit in a complex")

        env.store.complete(1, clock: env.clock)
        XCTAssertEqual(env.store.activeSession?.currentExercise?.exerciseID, Ex.squat, "One tap and on to the next exercise")
        let summary = try XCTUnwrap(env.store.finishSession())
        XCTAssertEqual(summary.exercisesDone, 1)
        XCTAssertEqual(summary.volumeKg, 0, "The body weight must not count for a complex")
        XCTAssertTrue(summary.records.isEmpty)

        let stats = env.store.stats(for: "crunch")
        XCTAssertEqual(stats.sessionsCount, 1, "It is recorded")
        XCTAssertTrue(stats.isComplexOnly)
        env.store.setComplex(false, for: "crunch")
        XCTAssertEqual(env.store.planSpecs(for: "crunch"), specs(4, 5, 20))
    }

    func testSwitchingAStartedExerciseOnlyCountsForNextTime() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat, Ex.legPress])
        env.store.setPlan(Ex.legPress, count: 3, weight: 100, reps: 12)
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        let squat = try card(env.store)

        env.store.setComplex(true, for: Ex.squat)
        XCTAssertEqual(try card(env.store), squat)
        env.store.setComplex(true, for: Ex.legPress)
        XCTAssertEqual(try card(env.store, 1).sets.count, 1)
        env.store.setComplex(false, for: Ex.legPress)
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(3, 100, 12))
    }

    func testReadyMadeComplexesAndSwappingThem() throws {
        let env = makeEnv()
        XCTAssertTrue(env.store.options(for: abs).isComplex)
        let workout = env.store.createWorkout(name: "Пресс", exerciseIDs: [abs])
        env.store.startSession(workoutID: workout.id)
        let id = try card(env.store).id

        env.store.swapSessionExercise(id, to: "crunch")
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(3, 0, 10), "A complex has no sets to hand over")
        XCTAssertFalse(try card(env.store).options.isComplex)
        env.store.swapSessionExercise(id, to: abs)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), [.complex])
        env.store.completeAll(clock: env.clock)
        XCTAssertNotNil(env.store.finishSession())
        XCTAssertEqual(env.store.stats(for: abs).sessionsCount, 1)
    }

    // MARK: Data of earlier versions

    func testDataWithoutTheNewFieldsIsRead() throws {
        let id = UUID()
        let plan = try JSONDecoder().decode(PlanSet.self, from: Data(#"{"id":"\#(id)","weight":60,"reps":8}"#.utf8))
        XCTAssertEqual(plan, PlanSet(id: id, weight: 60, reps: 8))
        XCTAssertEqual(try JSONDecoder().decode(SetSpec.self, from: Data(#"{"weight":60,"reps":8}"#.utf8)), spec(60, 8))
        let card = try JSONDecoder().decode(SessionExercise.self, from: Data(#"{"id":"\#(id)","exerciseID":"dumbbell-lunge","sets":[{"id":"\#(id)","weight":20,"reps":10,"doneOrder":0}]}"#.utf8))
        XCTAssertEqual(card.options, ExerciseOptions(), "Nobody said \"each leg\" back then")
        XCTAssertEqual(card.sets[0].spec, spec(20, 10))
        XCTAssertEqual(try JSONDecoder().decode(PersistedState.self, from: Data("{}".utf8)).exerciseOptions, [:])
    }

    func testTheWatchStartsTheSameWorkout() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [lunge, abs])
        env.store.setPlan(lunge, count: 2, weight: 20, reps: 10)
        env.store.setPlanToFailure(true, exerciseID: lunge)
        let ids = workout.exerciseIDs
        let snapshot = WatchSnapshot(
            styles: Dictionary(uniqueKeysWithValues: ids.map { ($0, env.store.style(for: $0)) }),
            targets: Dictionary(uniqueKeysWithValues: ids.map { ($0, env.store.planSpecs(for: $0)) })
        )
        let data = try PropertyListEncoder().encode(snapshot)
        let session = try PropertyListDecoder().decode(WatchSnapshot.self, from: data)
            .start(WatchPlan(id: workout.id, name: workout.name, exercises: ids))
        env.store.startSession(workoutID: workout.id)
        let phone = try XCTUnwrap(env.store.activeSession)
        XCTAssertEqual(session.exercises.map { $0.sets.map(\.spec) }, phone.exercises.map { $0.sets.map(\.spec) })
        XCTAssertEqual(session.exercises.map(\.options), phone.exercises.map(\.options))
    }

    // MARK: Words

    func testWords() {
        let leg = ExerciseStyle(options: ExerciseOptions(perSide: true), side: MuscleGroup.legs.side)
        XCTAssertEqual(Fmt.setLine(failure(60), bodyweight: false), "60 кг × до отказа")
        XCTAssertEqual(Fmt.setLine(failure(0, 14), bodyweight: true), "Свой вес × 14 (до отказа)")
        XCTAssertEqual(Fmt.setLine(spec(12, 10), leg), "12 кг × 10 на каждую ногу")
        XCTAssertEqual(Fmt.setLine(spec(0, 60), ExerciseStyle(bodyweight: true, timed: true)), "Свой вес × 60 с")
        XCTAssertEqual(Fmt.setLine(.complex, ExerciseStyle(options: ExerciseOptions(isComplex: true))), "Комплекс")
        XCTAssertEqual(Fmt.planSummary([failure(60), failure(60)], bodyweight: false), "60 кг × до отказа · 2 подхода")
        XCTAssertEqual(Fmt.planSummary(specs(2, 60, 8) + [failure(60)], bodyweight: false), "60 кг × 8, до отказа · 3 подхода")
        XCTAssertEqual(Fmt.planSummary([spec(12, 8), spec(12, 10)], leg), "12 кг × 8–10 на каждую ногу · 2 подхода")
        XCTAssertEqual(MuscleGroup.biceps.side, "на каждую руку")
    }

    // MARK: Replacements

    func testEveryExerciseHasAShortListOfReplacements() {
        let store = makeEnv().store
        let patterns = Set(ExerciseCatalog.builtIn.map(\.pattern))
        for (pattern, others) in Replacements.related {
            XCTAssertTrue(patterns.isSuperset(of: others + [pattern]), "Unknown movement near \(pattern)")
        }
        // Nothing stands in for stretching: the picker then shows the whole catalog.
        for exercise in ExerciseCatalog.builtIn where exercise.id != "stretching" {
            let found = store.replacements(for: exercise.id)
            XCTAssertGreaterThanOrEqual(found.all.count, 2, exercise.id)
            XCTAssertLessThanOrEqual(found.all.count, 14, "\(exercise.id): too much to read between two sets")
            XCTAssertEqual(Set(found.all.map(\.id)).count, found.all.count, exercise.id)
            XCTAssertFalse(found.all.contains { $0.id == exercise.id }, exercise.id)
            XCTAssertTrue(found.similar.allSatisfy { $0.pattern == exercise.pattern }, exercise.id)
        }
    }

    func testABusySmithMachineIsReplacedByOtherSquatsAndGluteWork() {
        let store = makeEnv().store
        let found = store.replacements(for: "smith-squat", excluding: [Ex.legPress])
        let similar = found.similar.map(\.id)
        XCTAssertTrue(Set(similar).isSuperset(of: [Ex.squat, "goblet-squat", "sumo-squat"]))
        XCTAssertFalse(similar.contains(Ex.legPress), "Already in the workout")
        XCTAssertNotEqual(found.similar.first?.equipment, .machine, "Free weights first when a machine is busy")
        XCTAssertTrue(found.sameMuscles.contains { $0.muscle == .glutes })
        for id in ["standing-calf-raise", "seated-leg-curl", Ex.bench, "plank"] {
            XCTAssertFalse(found.all.contains { $0.id == id }, id)
        }
    }

    func testAnOwnExerciseIsReplacedWithinItsMuscleGroup() throws {
        let env = makeEnv()
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Хаммер", muscle: .chest, equipment: .machine))
        let found = env.store.replacements(for: own.id)
        XCTAssertFalse(found.all.isEmpty)
        XCTAssertTrue(found.all.allSatisfy { $0.muscle == .chest })
        XCTAssertTrue(env.store.replacements(for: Ex.bench).all.contains(own), "And it is offered itself")
    }

    // MARK: Found in review

    func testTryingToFailureDuringTheWorkoutBringsTheNumbersBack() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Грудь", exerciseIDs: [Ex.bench])
        env.store.setPlan(Ex.bench, count: 3, weight: 60, reps: 12)
        let plan = env.store.plan(for: Ex.bench)
        env.store.updatePlanSet(exerciseID: Ex.bench, setID: plan[1].id, reps: 10)
        env.store.updatePlanSet(exerciseID: Ex.bench, setID: plan[2].id, reps: 8)
        env.store.startSession(workoutID: workout.id)
        let before = env.store.activeSession?.specs(at: 0)
        let id = try card(env.store).id
        env.store.setSessionToFailure(true, exerciseID: id)
        env.store.setSessionToFailure(false, exerciseID: id)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), before)
        let first = try card(env.store).sets[0].id
        env.store.updateSessionSet(exerciseID: id, setID: first, toFailure: true)
        env.store.updateSessionSet(exerciseID: id, setID: first, toFailure: false)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), before)
    }

    func testAnUnknownResultIsNoRecordToBeat() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Всё", exerciseIDs: [Ex.pullUp, "crunch", Ex.legPress])
        env.store.setPlanToFailure(true, exerciseID: Ex.pullUp)
        env.store.setComplex(true, for: "crunch")
        env.store.setComplex(true, for: Ex.legPress)
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()
        env.clock.advance(86_400)
        env.store.setPlanToFailure(false, exerciseID: Ex.pullUp)
        env.store.setComplex(false, for: "crunch")
        env.store.setComplex(false, for: Ex.legPress)
        env.store.setPlan(Ex.legPress, count: 3, weight: 100, reps: 10)
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        XCTAssertEqual(env.store.finishSession()?.records, [])
    }

    func testTryingAComplexKeepsWhatWasEnteredToday() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [Ex.legPress])
        env.store.startSession(workoutID: workout.id)
        let first = try card(env.store)
        env.store.updateSessionSet(exerciseID: first.id, setID: first.sets[0].id, weight: 60, reps: 8)
        env.store.addSessionSet(exerciseID: first.id)
        env.store.setComplex(true, for: Ex.legPress)
        env.store.setComplex(false, for: Ex.legPress)
        XCTAssertEqual(env.store.activeSession?.specs(at: 0), specs(4, 60, 8))
    }

    func testTheRestOfASwappedExerciseSurvivesAComplex() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Пресс", exerciseIDs: ["crunch"])
        env.store.setPlan("crunch", count: 5, weight: 0, reps: 20)
        env.store.startSession(workoutID: workout.id)
        env.store.complete(1, clock: env.clock)
        env.store.swapSessionExercise(try card(env.store).id, to: abs)
        env.store.swapSessionExercise(try card(env.store, 1).id, to: "reverse-crunch")
        XCTAssertEqual(env.store.activeSession?.specs(at: 1).count, 4, "Four sets were left")
    }

    func testTheSwitchWorksWhenTheCardDiffersFromTheSetting() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Ноги", exerciseIDs: [lunge])
        // Started by a watch that knew nothing about "each leg".
        let old = WatchSnapshot(targets: [lunge: specs(2, 20, 10)])
            .start(WatchPlan(id: workout.id, name: workout.name, exercises: [lunge]))
        var queue = WatchQueue()
        queue.append(.start(old), sessionID: old.id)
        env.store.receive(queue)
        XCTAssertFalse(try card(env.store).options.perSide)
        env.store.setPerSide(true, for: lunge)
        XCTAssertTrue(try card(env.store).options.perSide)
    }

    func testSetsAndAComplexOnOneDay() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Пресс", exerciseIDs: ["crunch"])
        env.store.setPlan("crunch", count: 2, weight: 5, reps: 20)
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        env.store.addSessionExercises(["crunch"])
        env.store.setComplex(true, for: "crunch")
        env.store.completeAll(clock: env.clock)
        env.store.finishSession()
        XCTAssertEqual(env.store.stats(for: "crunch").last?.sets, specs(2, 5, 20))
        XCTAssertEqual(env.store.stats(for: "crunch").last?.options.isComplex, false)
    }

    func testAPlankIsNotLiftedWeightAndItsSecondsDoNotBecomeReps() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Пресс", exerciseIDs: ["side-plank", "plank"])
        env.store.setPlan("side-plank", count: 3, weight: 0, reps: 60)
        env.store.setPlan("plank", count: 3, weight: 0, reps: 60)
        env.store.startSession(workoutID: workout.id)
        let plank = try card(env.store, 1).id
        env.store.swapSessionExercise(plank, to: "ab-wheel")
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(3, 0, 10))
        env.store.swapSessionExercise(plank, to: "plank")
        XCTAssertEqual(env.store.activeSession?.specs(at: 1), specs(3, 0, 60))
        env.store.completeAll(clock: env.clock)
        let summary = try XCTUnwrap(env.store.finishSession())
        XCTAssertEqual(summary.volumeKg, 0)
        XCTAssertEqual(summary.totalReps, 0)
    }

    func testAWorkoutOfComplexesHasNoSetsToSumUp() throws {
        let env = makeEnv()
        let workout = env.store.createWorkout(name: "Пресс", exerciseIDs: [abs])
        env.store.startSession(workoutID: workout.id)
        env.store.completeAll(clock: env.clock)
        XCTAssertEqual(env.store.finishSession()?.isComplexOnly, true)
    }

    func testTheWatchComparesWithHowItWasRecorded() {
        var snapshot = WatchSnapshot(styles: [lunge: ExerciseStyle(options: ExerciseOptions(perSide: true), side: "на каждую ногу")])
        let done = SessionSet(weight: 20, reps: 20, doneOrder: 0)
        snapshot.remember(SessionExercise(exerciseID: lunge, sets: [done]))
        XCTAssertEqual(snapshot.previousOptions?[lunge], ExerciseOptions())
        var complex = SessionExercise(exerciseID: lunge, sets: [SessionSet(weight: 0, reps: 0, doneOrder: 0)])
        complex.options.isComplex = true
        snapshot.remember(complex)
        XCTAssertEqual(snapshot.previous[lunge], [spec(20, 20)], "A complex has nothing to compare with")
    }

    func testTheSamePlaceIsNotOfferedAndOnlyFittingMovementsAre() throws {
        let env = makeEnv()
        func ids(_ id: String) -> [String] { env.store.replacements(for: id).all.map(\.id) }
        for group in Replacements.samePlace {
            XCTAssertTrue(group.allSatisfy { ExerciseCatalog.byID[$0] != nil })
            for id in group { XCTAssertTrue(group.isDisjoint(with: ids(id)), id) }
        }
        XCTAssertEqual(Set(ids("standing-calf-raise")), ["seated-calf-raise", "leg-press-calf-raise"])
        XCTAssertTrue(env.store.replacements(for: "barbell-shrug").all.allSatisfy { ["shrug", "upright-row"].contains($0.pattern) })
        XCTAssertTrue(env.store.replacements(for: "barbell-curl").all.allSatisfy { $0.muscle == .biceps })
        XCTAssertTrue(env.store.replacements(for: abs).all.allSatisfy { $0.muscle == .core })
        let press = ids(Ex.legPress)
        XCTAssertLessThan(try XCTUnwrap(press.firstIndex(of: "hack-squat")), try XCTUnwrap(press.firstIndex(of: "bodyweight-squat")))
        let own = try XCTUnwrap(env.store.createCustomExercise(name: "Носки со штангой", muscle: .legs, equipment: .barbell))
        XCTAssertEqual(ids(Ex.squat).last, own.id, "Offered, but after what is known to fit")
    }
}
