import Foundation

// MARK: - Profile

enum Gender: String, Codable, CaseIterable, Identifiable {
    case male
    case female

    var id: String { rawValue }

    var title: String {
        switch self {
        case .male: return "Мужчина"
        case .female: return "Женщина"
        }
    }
}

struct UserProfile: Codable, Equatable {
    var gender: Gender
    /// Body weight in kilograms. `nil` when the user skipped it.
    var weightKg: Double?
    /// Height in centimetres. `nil` when the user skipped it.
    var heightCm: Double?
    /// When `true` the app refreshes weight/height from Apple Health and writes finished workouts to it.
    var healthSyncEnabled: Bool
    /// When the values were typed in or measured. Apple Health only replaces them with a newer measurement.
    private(set) var weightDate: Date?
    private(set) var heightDate: Date?

    /// Typed in by the user. Zero clears the value.
    mutating func setWeight(_ kg: Double, at date: Date = Date()) {
        weightKg = kg > 0 ? kg : nil
        weightDate = date
    }

    mutating func setHeight(_ cm: Double, at date: Date = Date()) {
        heightCm = cm > 0 ? cm : nil
        heightDate = date
    }

    /// Measured values from Apple Health. An older measurement never overrides what the user typed later.
    mutating func takeMeasured(weight: Measured?, height: Measured?) {
        if let weight, weight.date > (weightDate ?? .distantPast) {
            (weightKg, weightDate) = (weight.value, weight.date)
        }
        if let height, height.date > (heightDate ?? .distantPast) {
            (heightCm, heightDate) = (height.value, height.date)
        }
    }

    struct Measured: Equatable {
        var value: Double
        var date: Date
    }

    init(gender: Gender, weightKg: Double? = nil, heightCm: Double? = nil, healthSyncEnabled: Bool = false) {
        self.gender = gender
        self.weightKg = weightKg
        self.heightCm = heightCm
        self.healthSyncEnabled = healthSyncEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gender = try c.decode(Gender.self, forKey: .gender)
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg)
        heightCm = try c.decodeIfPresent(Double.self, forKey: .heightCm)
        healthSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .healthSyncEnabled) ?? false
        weightDate = try c.decodeIfPresent(Date.self, forKey: .weightDate)
        heightDate = try c.decodeIfPresent(Date.self, forKey: .heightDate)
    }
}

// MARK: - Exercise catalog types

enum MuscleGroup: String, Codable, CaseIterable, Identifiable {
    case chest
    case back
    case shoulders
    case biceps
    case triceps
    case legs
    case glutes
    case core
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chest: return "Грудь"
        case .back: return "Спина"
        case .shoulders: return "Плечи"
        case .biceps: return "Бицепс"
        case .triceps: return "Трицепс"
        case .legs: return "Ноги"
        case .glutes: return "Ягодицы"
        case .core: return "Пресс"
        case .other: return "Другое"
        }
    }

    /// What "each side" means for exercises done with one leg or arm at a time.
    var side: String {
        switch self {
        case .legs, .glutes: return "на каждую ногу"
        case .chest, .back, .shoulders, .biceps, .triceps: return "на каждую руку"
        case .core, .other: return "на каждую сторону"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MuscleGroup(rawValue: raw) ?? .other
    }
}

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case barbell
    case dumbbell
    case machine
    case cable
    case bodyweight
    case kettlebell
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .barbell: return "Штанга"
        case .dumbbell: return "Гантели"
        case .machine: return "Тренажёр"
        case .cable: return "Блок"
        case .bodyweight: return "Свой вес"
        case .kettlebell: return "Гиря"
        case .other: return "Другое"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Equipment(rawValue: raw) ?? .other
    }
}

/// One exercise type ("Присед со штангой"). Built-in ones live in `ExerciseCatalog`,
/// user-made ones are persisted in the store.
struct ExerciseDef: Codable, Identifiable, Hashable {
    /// Stable identifier. Built-in exercises use readable slugs ("squat-barbell"),
    /// custom ones use "custom-<uuid>".
    var id: String
    var name: String
    var muscle: MuscleGroup
    var equipment: Equipment
    /// Movement pattern key ("squat", "hinge", "vertical-pull"...). Exercises sharing a pattern are analogs.
    var pattern: String
    /// Short technique cues shown on the exercise screen.
    var hint: [String]
    var isCustom: Bool
    /// Archived custom exercises are hidden from the picker but still resolve in history.
    var isArchived: Bool

    /// For bodyweight exercises the stored weight is *additional* weight (0 = just body weight).
    var isBodyweight: Bool { equipment == .bodyweight }

    init(
        id: String,
        name: String,
        muscle: MuscleGroup,
        equipment: Equipment,
        pattern: String,
        hint: [String] = [],
        isCustom: Bool = false,
        isArchived: Bool = false
    ) {
        self.id = id
        self.name = name
        self.muscle = muscle
        self.equipment = equipment
        self.pattern = pattern
        self.hint = hint
        self.isCustom = isCustom
        self.isArchived = isArchived
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        muscle = try c.decodeIfPresent(MuscleGroup.self, forKey: .muscle) ?? .other
        equipment = try c.decodeIfPresent(Equipment.self, forKey: .equipment) ?? .other
        pattern = try c.decodeIfPresent(String.self, forKey: .pattern) ?? ""
        hint = try c.decodeIfPresent([String].self, forKey: .hint) ?? []
        isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? true
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
    }

    /// Placeholder for an id that is no longer known (should not normally happen).
    static func unknown(_ id: String) -> ExerciseDef {
        ExerciseDef(id: id, name: "Упражнение", muscle: .other, equipment: .other, pattern: "", isCustom: true, isArchived: true)
    }
}

// MARK: - Sets and plans

/// Plain value of one set: weight in kg and repetitions.
struct SetSpec: Codable, Hashable {
    var weight: Double
    /// For a set to failure: how many were really done, 0 while that is not known.
    var reps: Int
    /// "До отказа": as many repetitions as possible.
    var toFailure: Bool

    init(weight: Double, reps: Int, toFailure: Bool = false) {
        self.weight = weight
        self.reps = reps
        self.toFailure = toFailure
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weight = try c.decode(Double.self, forKey: .weight)
        reps = try c.decode(Int.self, forKey: .reps)
        toFailure = try c.decodeIfPresent(Bool.self, forKey: .toFailure) ?? false
    }

    /// The set as a goal for next time: what comes out of a set to failure is open again.
    var goal: SetSpec { toFailure ? SetSpec(weight: weight, reps: 0, toFailure: true) : self }

    static let fallback = SetSpec(weight: 0, reps: 10)
    /// Offered for an exercise nobody has done yet. It remembers nothing, not even the number of sets.
    static let defaultPlan = [SetSpec](repeating: fallback, count: 3)
    /// The only "set" of an exercise recorded as a whole (see `ExerciseOptions.isComplex`).
    static let complex = SetSpec(weight: 0, reps: 0)
}

/// How an exercise is recorded. Remembered per exercise, like its sets.
struct ExerciseOptions: Codable, Hashable {
    /// The reps are meant for each leg, arm or side, not for both together.
    var perSide: Bool
    /// "Комплекс": no weights and no sets, only the fact that it was done (an abs video, stretching).
    var isComplex: Bool

    init(perSide: Bool = false, isComplex: Bool = false) {
        self.perSide = perSide
        self.isComplex = isComplex
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        perSide = try c.decodeIfPresent(Bool.self, forKey: .perSide) ?? false
        isComplex = try c.decodeIfPresent(Bool.self, forKey: .isComplex) ?? false
    }
}

/// Everything needed to put the sets of an exercise into words (see `Fmt`).
struct ExerciseStyle: Codable, Hashable {
    var bodyweight = false
    /// The reps are seconds.
    var timed = false
    var options = ExerciseOptions()
    /// "на каждую ногу".
    var side = MuscleGroup.other.side
}

/// One planned set of an exercise. The plan of an exercise is global: it is remembered
/// per exercise type and reused in every workout that contains this exercise.
struct PlanSet: Codable, Identifiable, Hashable {
    var id: UUID
    var weight: Double
    /// Stays while the set is "до отказа", so switching that off brings the number back.
    var reps: Int
    var toFailure: Bool

    init(id: UUID = UUID(), weight: Double, reps: Int, toFailure: Bool = false) {
        self.id = id
        self.weight = weight
        self.reps = reps
        self.toFailure = toFailure
    }

    init(_ spec: SetSpec) {
        self.init(weight: spec.weight, reps: spec.reps, toFailure: spec.toFailure)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        weight = try c.decode(Double.self, forKey: .weight)
        reps = try c.decode(Int.self, forKey: .reps)
        toFailure = try c.decodeIfPresent(Bool.self, forKey: .toFailure) ?? false
    }

    var spec: SetSpec { SetSpec(weight: weight, reps: reps, toFailure: toFailure).goal }

    mutating func setToFailure(_ on: Bool) {
        toFailure = on
        // Remembered from a workout "до отказа": there was no number to come back to.
        if !on, reps < 1 { reps = SetSpec.fallback.reps }
    }
}

// MARK: - Workout templates

struct WorkoutEntry: Codable, Identifiable, Hashable {
    var id: UUID
    var exerciseID: String

    init(id: UUID = UUID(), exerciseID: String) {
        self.id = id
        self.exerciseID = exerciseID
    }
}

/// A workout template: a named, ordered list of exercises. Weights and sets come from the exercise plans.
struct Workout: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var entries: [WorkoutEntry]
    var createdAt: Date
    var lastPerformedAt: Date?
    var restSeconds: Int?
    var restDuration: Int { restSeconds ?? 120 }

    init(id: UUID = UUID(), name: String, entries: [WorkoutEntry] = [], createdAt: Date, lastPerformedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.entries = entries
        self.createdAt = createdAt
        self.lastPerformedAt = lastPerformedAt
    }

    var exerciseIDs: [String] { entries.map(\.exerciseID) }
}

/// Limits shared by the editors.
enum Limits {
    static let maxWeight: Double = 999.5
    static let maxReps = 999
    static let maxSetsPerExercise = 20
    static let maxNameLength = 60

    static func clampWeight(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        // Keep at most two fraction digits so 32.5 / 1.25 kg plates work.
        let rounded = (value * 100).rounded() / 100
        return min(max(rounded, 0), maxWeight)
    }

    static func clampReps(_ value: Int) -> Int {
        min(max(value, 1), maxReps)
    }
}
