import Foundation

/// Everything except finished sessions. Small, rewritten on every change.
struct PersistedState: Codable, Equatable {
    var watchReceipts: [UUID: Int] = [:]
    /// How exercises are recorded, where the user changed the default.
    var exerciseOptions: [String: ExerciseOptions] = [:]
    var schemaVersion: Int
    var profile: UserProfile?
    var customExercises: [ExerciseDef]
    var plans: [String: [PlanSet]]
    var workouts: [Workout]
    var activeSession: WorkoutSession?

    static let currentSchemaVersion = 1

    init(
        schemaVersion: Int = PersistedState.currentSchemaVersion,
        profile: UserProfile? = nil,
        customExercises: [ExerciseDef] = [],
        plans: [String: [PlanSet]] = [:],
        workouts: [Workout] = [],
        activeSession: WorkoutSession? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.profile = profile
        self.customExercises = customExercises
        self.plans = plans
        self.workouts = workouts
        self.activeSession = activeSession
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        watchReceipts = try c.decodeIfPresent([UUID: Int].self, forKey: .watchReceipts) ?? [:]
        exerciseOptions = try c.decodeIfPresent([String: ExerciseOptions].self, forKey: .exerciseOptions) ?? [:]
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        profile = try c.decodeIfPresent(UserProfile.self, forKey: .profile)
        customExercises = try c.decodeIfPresent([ExerciseDef].self, forKey: .customExercises) ?? []
        plans = try c.decodeIfPresent([String: [PlanSet]].self, forKey: .plans) ?? [:]
        workouts = try c.decodeIfPresent([Workout].self, forKey: .workouts) ?? []
        activeSession = try c.decodeIfPresent(WorkoutSession.self, forKey: .activeSession)
    }
}

/// Storage backend of `AppStore`. All data stays on the device.
protocol Persistence: AnyObject {
    func loadState() -> PersistedState?
    func loadHistory() -> [WorkoutSession]
    /// `false` when the data did not reach the disk.
    func saveState(_ state: PersistedState) -> Bool
    func saveHistory(_ history: [WorkoutSession]) -> Bool
}

/// JSON files in Application Support. Writes are atomic; an unreadable file is moved aside, never overwritten.
final class FilePersistence: Persistence {
    private let directory: URL
    private let fileManager = FileManager.default

    private var stateURL: URL { directory.appendingPathComponent("state.json") }
    private var historyURL: URL { directory.appendingPathComponent("history.json") }

    init(directory: URL) {
        self.directory = directory
    }

    /// `Application Support/GYM` inside the app sandbox.
    static func standard() -> FilePersistence {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return FilePersistence(directory: base.appendingPathComponent("GYM", isDirectory: true))
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    func loadState() -> PersistedState? {
        load(PersistedState.self, from: stateURL)
    }

    func loadHistory() -> [WorkoutSession] {
        load([WorkoutSession].self, from: historyURL) ?? []
    }

    @discardableResult
    func saveState(_ state: PersistedState) -> Bool {
        save(state, to: stateURL)
    }

    @discardableResult
    func saveHistory(_ history: [WorkoutSession]) -> Bool {
        save(history, to: historyURL)
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try Self.makeDecoder().decode(type, from: data)
        } catch {
            // Keep the unreadable file for recovery instead of silently replacing the user's data.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = url.deletingPathExtension().appendingPathExtension("corrupt-\(stamp).json")
            try? fileManager.moveItem(at: url, to: backup)
            return nil
        }
    }

    private func save<T: Encodable>(_ value: T, to url: URL) -> Bool {
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try Self.makeEncoder().encode(value)
            try data.write(to: url, options: [.atomic])
            return true
        } catch {
            #if DEBUG
            print("GYM: failed to save \(url.lastPathComponent): \(error)")
            #endif
            return false
        }
    }
}

/// In-memory backend for tests and previews.
final class MemoryPersistence: Persistence {
    var state: PersistedState?
    var history: [WorkoutSession]
    private(set) var stateSaveCount = 0
    private(set) var historySaveCount = 0
    /// Simulates a full disk.
    var failsToSave = false

    init(state: PersistedState? = nil, history: [WorkoutSession] = []) {
        self.state = state
        self.history = history
    }

    func loadState() -> PersistedState? { state }
    func loadHistory() -> [WorkoutSession] { history }

    @discardableResult
    func saveState(_ state: PersistedState) -> Bool {
        guard !failsToSave else { return false }
        self.state = state
        stateSaveCount += 1
        return true
    }

    @discardableResult
    func saveHistory(_ history: [WorkoutSession]) -> Bool {
        guard !failsToSave else { return false }
        self.history = history
        historySaveCount += 1
        return true
    }
}
