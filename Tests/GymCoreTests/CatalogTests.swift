import XCTest
@testable import GymCore

/// Guards the built-in exercise library and the ready-made workouts: ids are referenced by saved plans and
/// history, so they must stay unique and stable, and the content must stay complete enough for the UI.
final class CatalogTests: XCTestCase {
    private let catalog = ExerciseCatalog.builtIn

    /// Ids that shipped first; demo data, tests and saved data rely on them.
    private let legacyIDs = ["squat-barbell", "leg-press", "romanian-deadlift", "bench-press", "lat-pulldown", "pull-up"]

    private func isKebabCase(_ value: String) -> Bool {
        value.range(of: "^[a-z0-9]+(-[a-z0-9]+)*$", options: .regularExpression) != nil
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Same folding the store uses to detect a duplicate name when the user creates an exercise.
    private func folded(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private func duplicates<T: Hashable>(_ values: [T]) -> [T] {
        var seen = Set<T>()
        var result: [T] = []
        for value in values where !seen.insert(value).inserted {
            result.append(value)
        }
        return result
    }

    // MARK: - Exercises

    func testCatalogSize() {
        XCTAssertTrue((90...110).contains(catalog.count), "Catalog has \(catalog.count) exercises")
    }

    func testIDsAreUniqueAndKebabCase() {
        XCTAssertEqual(duplicates(catalog.map(\.id)), [])
        for exercise in catalog {
            XCTAssertTrue(isKebabCase(exercise.id), "Bad id: \(exercise.id)")
            XCTAssertFalse(exercise.id.hasPrefix("custom-"), "\(exercise.id) clashes with the custom id namespace")
        }
    }

    func testLegacyIDsExist() {
        for id in legacyIDs {
            XCTAssertNotNil(ExerciseCatalog.byID[id], "Missing legacy id \(id)")
        }
    }

    func testNamesAreUniqueNonEmptyAndShort() {
        XCTAssertEqual(duplicates(catalog.map { folded($0.name) }), [])
        for exercise in catalog {
            XCTAssertFalse(trimmed(exercise.name).isEmpty, "\(exercise.id): empty name")
            XCTAssertEqual(exercise.name, trimmed(exercise.name), "\(exercise.id): name has stray whitespace")
            XCTAssertFalse(exercise.name.contains("  "), "\(exercise.id): double space in name")
            XCTAssertLessThanOrEqual(exercise.name.count, 45, "\(exercise.id): name is too long")
            XCTAssertLessThanOrEqual(exercise.name.count, Limits.maxNameLength, "\(exercise.id): name is too long")
            XCTAssertEqual(exercise.name.first?.isUppercase, true, "\(exercise.id): name must start with a capital")
        }
    }

    func testEveryExerciseHasThreeShortHints() {
        for exercise in catalog {
            XCTAssertEqual(exercise.hint.count, 3, "\(exercise.id): expected 3 hints")
            XCTAssertEqual(duplicates(exercise.hint), [], "\(exercise.id): repeated hint")
            for hint in exercise.hint {
                XCTAssertFalse(trimmed(hint).isEmpty, "\(exercise.id): empty hint")
                XCTAssertEqual(hint, trimmed(hint), "\(exercise.id): hint has stray whitespace")
                XCTAssertFalse(hint.contains("  "), "\(exercise.id): double space in hint")
                XCTAssertTrue(hint.hasSuffix("."), "\(exercise.id): hint must end with a period: \(hint)")
                XCTAssertLessThanOrEqual(hint.count, 70, "\(exercise.id): hint is too long: \(hint)")
                XCTAssertEqual(hint.first?.isUppercase, true, "\(exercise.id): hint must start with a capital: \(hint)")
            }
        }
    }

    func testEveryPatternIsSharedByAtLeastTwoExercises() {
        var usage: [String: Int] = [:]
        for exercise in catalog {
            XCTAssertTrue(isKebabCase(exercise.pattern), "\(exercise.id): bad pattern '\(exercise.pattern)'")
            usage[exercise.pattern, default: 0] += 1
        }
        for (pattern, count) in usage {
            XCTAssertGreaterThanOrEqual(count, 2, "Pattern '\(pattern)' is used by a single exercise")
        }
    }

    func testEveryMuscleGroupIsCovered() {
        for muscle in MuscleGroup.allCases where muscle != .other {
            let count = catalog.filter { $0.muscle == muscle }.count
            XCTAssertGreaterThanOrEqual(count, 6, "\(muscle.rawValue) has only \(count) exercises")
        }
        XCTAssertEqual(catalog.filter { $0.muscle == .other }.map(\.id), [])
    }

    func testEveryEquipmentKindIsCovered() {
        for equipment in Equipment.allCases where equipment != .other {
            let count = catalog.filter { $0.equipment == equipment }.count
            XCTAssertGreaterThanOrEqual(count, 3, "\(equipment.rawValue) has only \(count) exercises")
        }
        XCTAssertEqual(catalog.filter { $0.equipment == .other }.map(\.id), [])
    }

    func testBuiltInsAreNeitherCustomNorArchived() {
        for exercise in catalog {
            XCTAssertFalse(exercise.isCustom, exercise.id)
            XCTAssertFalse(exercise.isArchived, exercise.id)
        }
    }

    func testBodyweightFlagMatchesTheLoad() {
        // The load is the body itself: the stored weight is additional weight.
        for id in ["pull-up", "chin-up", "push-up", "chest-dip", "plank", "crunch", "hanging-leg-raise", "bodyweight-squat"] {
            XCTAssertEqual(ExerciseCatalog.byID[id]?.isBodyweight, true, id)
        }
        // External load, even when the name sounds like a bodyweight movement.
        for id in ["squat-barbell", "bench-press", "lat-pulldown", "assisted-pull-up", "step-up", "leg-press"] {
            XCTAssertEqual(ExerciseCatalog.byID[id]?.isBodyweight, false, id)
        }
    }

    func testByIDCoversTheWholeCatalog() {
        XCTAssertEqual(ExerciseCatalog.byID.count, catalog.count)
        for exercise in catalog {
            XCTAssertEqual(ExerciseCatalog.byID[exercise.id], exercise)
        }
    }

    /// The owner's sketch shows these exercises; they must be available out of the box.
    func testExercisesFromTheSketchArePresent() {
        let expected: [(id: String, name: String)] = [
            ("squat-barbell", "Приседания со штангой"),
            ("hip-abduction", "Разведение ног в тренажёре"),
            ("romanian-deadlift", "Румынская тяга"),
            ("step-up", "Зашагивания на платформу"),
            ("lat-pulldown", "Тяга верхнего блока"),
            ("pull-up", "Подтягивания"),
        ]
        for item in expected {
            XCTAssertEqual(ExerciseCatalog.byID[item.id]?.name, item.name)
        }
    }

    /// Catches Latin look-alike letters typed into Russian copy ("A" instead of "А").
    func testRussianCopyHasNoLatinLetters() {
        let allowedLatin = ["EZ"]
        var texts = catalog.flatMap { [$0.name] + $0.hint }
        texts += WorkoutPresets.all.flatMap { [$0.name, $0.subtitle] }
        for text in texts {
            var cleaned = text
            for token in allowedLatin {
                cleaned = cleaned.replacingOccurrences(of: token, with: "")
            }
            let latin = cleaned.unicodeScalars.filter { $0.isASCII && $0.properties.isAlphabetic }
            XCTAssertTrue(latin.isEmpty, "Latin letters in: \(text)")
        }
    }

    // MARK: - Analogs

    func testEveryBuiltInExerciseHasAnalogs() {
        let store = AppStore(persistence: MemoryPersistence())
        for exercise in catalog {
            let analogs = store.analogs(for: exercise.id)
            XCTAssertFalse(analogs.isEmpty, "\(exercise.id) has no analogs")
            XCTAssertFalse(analogs.contains { $0.id == exercise.id }, "\(exercise.id) is its own analog")
            XCTAssertEqual(analogs.first?.pattern, exercise.pattern, "\(exercise.id): the first analog must share the pattern")
            XCTAssertEqual(duplicates(analogs.map(\.id)), [], "\(exercise.id): repeated analog")
        }
    }

    // MARK: - Presets

    func testPresetsAreWellFormed() {
        let presets = WorkoutPresets.all
        XCTAssertTrue((7...9).contains(presets.count), "There are \(presets.count) presets")
        XCTAssertEqual(duplicates(presets.map(\.id)), [])
        XCTAssertEqual(duplicates(presets.map { folded($0.name) }), [])

        for preset in presets {
            XCTAssertTrue(isKebabCase(preset.id), "Bad preset id: \(preset.id)")
            XCTAssertFalse(trimmed(preset.name).isEmpty, "\(preset.id): empty name")
            XCTAssertEqual(preset.name, trimmed(preset.name), "\(preset.id): name has stray whitespace")
            XCTAssertLessThanOrEqual(preset.name.count, Limits.maxNameLength, "\(preset.id): name is too long")
            XCTAssertFalse(trimmed(preset.subtitle).isEmpty, "\(preset.id): empty subtitle")
            XCTAssertLessThanOrEqual(preset.subtitle.count, 45, "\(preset.id): subtitle is too long")
            XCTAssertFalse(preset.subtitle.hasSuffix("."), "\(preset.id): subtitle is a list, not a sentence")

            XCTAssertTrue((4...6).contains(preset.exerciseIDs.count), "\(preset.id) has \(preset.exerciseIDs.count) exercises")
            XCTAssertEqual(duplicates(preset.exerciseIDs), [], "\(preset.id): repeated exercise")
            for id in preset.exerciseIDs {
                XCTAssertNotNil(ExerciseCatalog.byID[id], "\(preset.id) references unknown exercise \(id)")
            }
        }
    }

    /// A preset must turn into a workout that can be started right away with the default 3 × 10 plan.
    func testEveryPresetCreatesAStartableWorkout() {
        for preset in WorkoutPresets.all {
            let store = AppStore(persistence: MemoryPersistence())
            let workout = store.createWorkout(name: preset.name, exerciseIDs: preset.exerciseIDs)
            XCTAssertEqual(workout.name, preset.name)
            XCTAssertEqual(workout.exerciseIDs, preset.exerciseIDs)
            XCTAssertTrue(store.startSession(workoutID: workout.id), preset.id)
            XCTAssertEqual(store.activeSession?.totalSets, preset.exerciseIDs.count * AppStore.defaultPlanSpecs.count, preset.id)
            XCTAssertEqual(store.activeSession?.exercises.map(\.exerciseID), preset.exerciseIDs, preset.id)
        }
    }
}
