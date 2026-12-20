import XCTest
@testable import GymCore

/// Value types that end up in the files on the phone: they must encode, decode and tolerate older or damaged data.
final class ModelsTests: XCTestCase {
    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    // MARK: - Titles shown in the UI

    func testEveryEnumCaseHasItsOwnRussianTitle() {
        XCTAssertEqual(Gender.allCases.map(\.title), ["Мужчина", "Женщина"])
        XCTAssertEqual(Set(MuscleGroup.allCases.map(\.title)).count, MuscleGroup.allCases.count)
        XCTAssertEqual(Set(Equipment.allCases.map(\.title)).count, Equipment.allCases.count)
        XCTAssertTrue(MuscleGroup.allCases.allSatisfy { !$0.title.isEmpty })
        XCTAssertTrue(Equipment.allCases.allSatisfy { !$0.title.isEmpty })
        XCTAssertEqual(Equipment.bodyweight.title, "Свой вес")
        XCTAssertEqual(MuscleGroup.legs.title, "Ноги")
    }

    func testEnumIdentityIsTheRawValue() {
        XCTAssertEqual(Gender.female.id, "female")
        XCTAssertEqual(MuscleGroup.glutes.id, "glutes")
        XCTAssertEqual(Equipment.kettlebell.id, "kettlebell")
    }

    // MARK: - Tolerant decoding

    func testUnknownMuscleAndEquipmentBecomeOther() throws {
        XCTAssertEqual(try decode([MuscleGroup].self, #"["legs", "forearms", "core"]"#), [.legs, .other, .core])
        XCTAssertEqual(try decode([Equipment].self, #"["barbell", "sled", "bodyweight"]"#), [.barbell, .other, .bodyweight])
    }

    func testUnknownGenderIsAnError() {
        // The theme depends on it: better no profile (onboarding again) than a guessed one.
        XCTAssertThrowsError(try decode(Gender.self, #""robot""#))
        XCTAssertThrowsError(try decode(UserProfile.self, #"{"gender": "robot", "weightKg": 80}"#))
        XCTAssertThrowsError(try decode(UserProfile.self, #"{"weightKg": 80}"#))
    }

    func testEnumsRoundTrip() throws {
        XCTAssertEqual(try roundTrip(Gender.allCases), Gender.allCases)
        XCTAssertEqual(try roundTrip(MuscleGroup.allCases), MuscleGroup.allCases)
        XCTAssertEqual(try roundTrip(Equipment.allCases), Equipment.allCases)
    }

    // MARK: - Profile

    func testProfileRoundTrip() throws {
        let full = UserProfile(gender: .female, weightKg: 58.5, heightCm: 166.5, healthSyncEnabled: true)
        let minimal = UserProfile(gender: .male)

        XCTAssertEqual(try roundTrip(full), full)
        XCTAssertEqual(try roundTrip(minimal), minimal)
        XCTAssertNil(minimal.weightKg)
        XCTAssertNil(minimal.heightCm)
        XCTAssertFalse(minimal.healthSyncEnabled)
    }

    // MARK: - Exercises

    func testExerciseDefinitionRoundTrip() throws {
        let own = ExerciseDef(
            id: "custom-1",
            name: "Разгибание рук на верхнем блоке с канатной рукоятью",
            muscle: .triceps,
            equipment: .cable,
            pattern: "triceps-extension",
            hint: ["Локти прижаты.", "Без рывков."],
            isCustom: true,
            isArchived: true
        )
        XCTAssertEqual(try roundTrip(own), own)

        for builtIn in ExerciseCatalog.builtIn.prefix(20) {
            XCTAssertEqual(try roundTrip(builtIn), builtIn, builtIn.id)
        }
    }

    func testExerciseDefinitionDefaults() throws {
        let minimal = try decode(ExerciseDef.self, #"{"id": "custom-9", "name": "Моё"}"#)

        XCTAssertEqual(minimal, ExerciseDef(id: "custom-9", name: "Моё", muscle: .other, equipment: .other, pattern: "", isCustom: true))
        XCTAssertThrowsError(try decode(ExerciseDef.self, #"{"name": "Без id"}"#))
        XCTAssertThrowsError(try decode(ExerciseDef.self, #"{"id": "custom-9"}"#))
    }

    func testOnlyBodyweightEquipmentMakesABodyweightExercise() {
        for equipment in Equipment.allCases {
            let exercise = ExerciseDef(id: "x", name: "x", muscle: .other, equipment: equipment, pattern: "")
            XCTAssertEqual(exercise.isBodyweight, equipment == .bodyweight, equipment.rawValue)
        }
    }

    func testUnknownExercisePlaceholder() {
        let unknown = ExerciseDef.unknown("gone")
        XCTAssertEqual(unknown.id, "gone")
        XCTAssertFalse(unknown.name.isEmpty)
        XCTAssertTrue(unknown.isArchived, "Never offered in the picker")
        XCTAssertFalse(unknown.isBodyweight)
        XCTAssertEqual(unknown.pattern, "")
    }

    // MARK: - Sets, plans, workouts

    func testSpecConversions() {
        let value = spec(32.5, 8)
        let planned = PlanSet(value)
        let performed = SessionSet(value)

        XCTAssertEqual(planned.spec, value)
        XCTAssertEqual(performed.spec, value)
        XCTAssertFalse(performed.isDone)
        XCTAssertNil(performed.completedAt)
        XCTAssertNotEqual(PlanSet(value).id, planned.id, "Every planned set has its own identity")
        XCTAssertNotEqual(SessionSet(value).id, performed.id)
        XCTAssertEqual(SetSpec.fallback, spec(0, 10))
    }

    func testPlanSetAndWorkoutRoundTrip() throws {
        let plan = [PlanSet(weight: 100, reps: 5), PlanSet(weight: 102.5, reps: 3), PlanSet(weight: 1.25, reps: 20)]
        XCTAssertEqual(try roundTrip(plan), plan)

        let created = Date(timeIntervalSince1970: 1_800_000_000)
        let workout = Workout(
            name: "Тренировка ног",
            entries: [WorkoutEntry(exerciseID: Ex.squat), WorkoutEntry(exerciseID: Ex.legPress)],
            createdAt: created,
            lastPerformedAt: created.addingTimeInterval(86_400)
        )
        let never = Workout(name: "Пустая", createdAt: created)

        XCTAssertEqual(try roundTrip(workout), workout)
        XCTAssertEqual(try roundTrip(never), never)
        XCTAssertEqual(workout.exerciseIDs, [Ex.squat, Ex.legPress])
        XCTAssertEqual(never.exerciseIDs, [])
        XCTAssertNil(never.lastPerformedAt)
    }

    func testPersistedStateRoundTripWithEverythingInIt() throws {
        var running = makeLegSession(sets: 2)
        running.complete(3)
        let created = Date(timeIntervalSince1970: 1_800_000_000)
        let state = PersistedState(
            profile: UserProfile(gender: .female, weightKg: 58, heightCm: 166, healthSyncEnabled: true),
            customExercises: [ExerciseDef(id: "custom-1", name: "Жим в хаммере", muscle: .chest, equipment: .machine, pattern: "", isCustom: true)],
            plans: [Ex.squat: [PlanSet(weight: 100, reps: 5)], "custom-1": [PlanSet(weight: 55, reps: 9), PlanSet(weight: 55, reps: 9)]],
            workouts: [Workout(name: "Ноги", entries: [WorkoutEntry(exerciseID: Ex.squat)], createdAt: created)],
            activeSession: running
        )

        let decoded = try roundTrip(state)

        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.activeSession?.currentPosition, running.currentPosition)
        XCTAssertEqual(try roundTrip(PersistedState()), PersistedState())
    }

    func testPersistedStateWithADamagedPartIsRejectedAsAWhole() {
        // FilePersistence then moves the file aside instead of loading half of the user's data.
        XCTAssertThrowsError(try decode(PersistedState.self, #"{"workouts": [{"name": "Без id"}]}"#))
        XCTAssertThrowsError(try decode(PersistedState.self, #"{"plans": {"squat-barbell": [{"weight": "тяжело", "reps": 5}]}}"#))
        XCTAssertThrowsError(try decode(PersistedState.self, #"{"profile": {"gender": "robot"}}"#))
    }

    // MARK: - Limits

    func testWeightLimitKeepsTwoDecimals() {
        XCTAssertEqual(Limits.clampWeight(1.256), 1.26)
        XCTAssertEqual(Limits.clampWeight(1.254), 1.25)
        XCTAssertEqual(Limits.clampWeight(2.5), 2.5)
        XCTAssertEqual(Limits.clampWeight(0.004), 0)
        XCTAssertEqual(Limits.clampWeight(0.1 + 0.2), 0.3, "Arithmetic noise is removed")
        XCTAssertEqual(Limits.clampWeight(.greatestFiniteMagnitude), Limits.maxWeight)
        XCTAssertEqual(Limits.clampWeight(.infinity), 0, "Not a number the user could have meant")
        XCTAssertEqual(Limits.clampWeight(-0.0).sign, .plus, "No negative zero in the saved data")
    }

    func testLimitsAreSane() {
        XCTAssertGreaterThanOrEqual(Limits.maxWeight, 500)
        XCTAssertGreaterThanOrEqual(Limits.maxReps, 100)
        XCTAssertGreaterThanOrEqual(Limits.maxSetsPerExercise, AppStore.defaultPlanSpecs.count)
        XCTAssertGreaterThan(Limits.maxNameLength, " (копия)".count + 10)
        XCTAssertTrue(AppStore.defaultPlanSpecs.allSatisfy { $0.weight == Limits.clampWeight($0.weight) && $0.reps == Limits.clampReps($0.reps) })
    }
}
