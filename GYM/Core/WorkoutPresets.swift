import Foundation

/// Ready-made workout offered on the empty home screen and in the "new workout" sheet.
struct WorkoutPreset: Identifiable, Hashable {
    var id: String
    var name: String
    var subtitle: String
    /// Ids from `ExerciseCatalog.builtIn`.
    var exerciseIDs: [String]
}

enum WorkoutPresets {
    static let all: [WorkoutPreset] = [
        WorkoutPreset(
            id: "legs",
            name: "Ноги",
            subtitle: "Приседания, жим ногами, румынская тяга",
            exerciseIDs: [
                "squat-barbell", "leg-press", "romanian-deadlift",
                "leg-extension", "lying-leg-curl", "standing-calf-raise",
            ]
        ),
        WorkoutPreset(
            id: "chest-triceps",
            name: "Грудь и трицепс",
            subtitle: "Жим лёжа, жим гантелей, трицепс на блоке",
            exerciseIDs: [
                "bench-press", "incline-dumbbell-press", "cable-crossover",
                "triceps-pushdown", "skull-crusher",
            ]
        ),
        WorkoutPreset(
            id: "back-biceps",
            name: "Спина и бицепс",
            subtitle: "Подтягивания, тяги блока, подъём на бицепс",
            exerciseIDs: [
                "pull-up", "lat-pulldown", "seated-cable-row",
                "dumbbell-row", "barbell-curl", "hammer-curl",
            ]
        ),
        WorkoutPreset(
            id: "shoulders",
            name: "Плечи",
            subtitle: "Жим гантелей сидя, махи, тяга к лицу",
            exerciseIDs: [
                "seated-dumbbell-press", "dumbbell-lateral-raise", "reverse-dumbbell-fly",
                "face-pull", "dumbbell-shrug",
            ]
        ),
        WorkoutPreset(
            id: "arms",
            name: "Руки",
            subtitle: "Подъём на бицепс, молотки, трицепс",
            exerciseIDs: [
                "barbell-curl", "hammer-curl", "cable-curl",
                "close-grip-bench-press", "triceps-pushdown", "overhead-dumbbell-extension",
            ]
        ),
        WorkoutPreset(
            id: "glutes-legs",
            name: "Ягодицы и ноги",
            subtitle: "Ягодичный мост, выпады, разведение ног",
            exerciseIDs: [
                "barbell-hip-thrust", "bulgarian-split-squat", "dumbbell-romanian-deadlift",
                "step-up", "hip-abduction", "cable-kickback",
            ]
        ),
        WorkoutPreset(
            id: "full-body-a",
            name: "Всё тело А",
            subtitle: "Приседания, жим лёжа, тяга верхнего блока",
            exerciseIDs: [
                "squat-barbell", "bench-press", "lat-pulldown",
                "seated-dumbbell-press", "barbell-curl", "plank",
            ]
        ),
        WorkoutPreset(
            id: "full-body-b",
            name: "Всё тело Б",
            subtitle: "Жим ногами, румынская тяга, жим гантелей",
            exerciseIDs: [
                "leg-press", "romanian-deadlift", "dumbbell-bench-press",
                "seated-cable-row", "dumbbell-lateral-raise", "crunch",
            ]
        ),
        WorkoutPreset(
            id: "abs",
            name: "Пресс",
            subtitle: "Скручивания, подъём коленей, планка",
            exerciseIDs: [
                "crunch", "hanging-knee-raise", "reverse-crunch",
                "russian-twist", "plank",
            ]
        ),
    ]
}
