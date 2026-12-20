import XCTest
@testable import GymCore

/// The real storage: JSON files in a folder. Uses a private temporary directory per test.
final class FilePersistenceTests: XCTestCase {
    private var directory: URL!
    private let fileManager = FileManager.default

    private var stateURL: URL { directory.appendingPathComponent("state.json") }
    private var historyURL: URL { directory.appendingPathComponent("history.json") }

    override func setUpWithError() throws {
        directory = fileManager.temporaryDirectory
            .appendingPathComponent("GymCoreTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("GYM", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? fileManager.removeItem(at: directory.deletingLastPathComponent())
    }

    private func files() -> [String] {
        ((try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    private func write(_ text: String, to url: URL) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// State with every kind of data in it. Dates are whole seconds so they survive the millisecond encoding exactly.
    private func sampleState() -> PersistedState {
        let created = Date(timeIntervalSince1970: 1_800_000_000)
        var running = makeLegSession(sets: 2)
        running.complete(3)
        running.swapExercise(running.exercises[1].id, to: Ex.bench, plannedSets: [spec(62.5, 8)])
        return PersistedState(
            profile: UserProfile(gender: .female, weightKg: 58.5, heightCm: 166, healthSyncEnabled: true),
            customExercises: [
                ExerciseDef(id: "custom-1", name: "Жим в хаммере", muscle: .chest, equipment: .machine, pattern: "", hint: ["Локти под кистями."], isCustom: true),
                ExerciseDef(id: "custom-2", name: "Старое", muscle: .other, equipment: .other, pattern: "", isCustom: true, isArchived: true),
            ],
            plans: [
                Ex.squat: [PlanSet(weight: 100, reps: 5), PlanSet(weight: 102.5, reps: 3)],
                Ex.pullUp: [PlanSet(weight: 0, reps: 12)],
                "custom-1": [PlanSet(weight: 1.25, reps: 20)],
            ],
            workouts: [
                Workout(name: "Тренировка ног", entries: [WorkoutEntry(exerciseID: Ex.squat), WorkoutEntry(exerciseID: Ex.legPress)], createdAt: created, lastPerformedAt: created.addingTimeInterval(3_600)),
                Workout(name: "Пустая", createdAt: created),
            ],
            activeSession: running
        )
    }

    private func sampleHistory() -> [WorkoutSession] {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        return [
            finishedSession(workoutID: UUID(), start: start.addingTimeInterval(86_400), minutes: 52, exercises: [
                (id: Ex.squat, done: [spec(100, 5), spec(102.5, 3)], undone: [spec(102.5, 3)]),
                (id: Ex.pullUp, done: specs(2, 0, 12), undone: []),
            ]),
            finishedSession(start: start, minutes: 38, done: [("custom-1", specs(3, 1.25, 20))]),
        ]
    }

    // MARK: - Missing files

    func testMissingDirectoryLoadsNothingAndCreatesNothing() {
        let persistence = FilePersistence(directory: directory)

        XCTAssertNil(persistence.loadState())
        XCTAssertEqual(persistence.loadHistory(), [])
        XCTAssertFalse(fileManager.fileExists(atPath: directory.path), "Reading must not create files")
    }

    func testStoreOnAnEmptyDirectoryStartsClean() {
        let store = AppStore(persistence: FilePersistence(directory: directory))
        XCTAssertFalse(store.isOnboarded)
        XCTAssertTrue(store.workouts.isEmpty)
        XCTAssertTrue(store.history.isEmpty)
        XCTAssertEqual(files(), [])
    }

    func testOnlyOneOfTheTwoFilesExists() {
        let state = sampleState()
        FilePersistence(directory: directory).saveState(state)
        XCTAssertEqual(files(), ["state.json"])

        let reader = FilePersistence(directory: directory)
        XCTAssertEqual(reader.loadState(), state)
        XCTAssertEqual(reader.loadHistory(), [])
        XCTAssertEqual(files(), ["state.json"])
    }

    func testOnlyTheHistoryFileExists() {
        let history = sampleHistory()
        FilePersistence(directory: directory).saveHistory(history)

        let reader = FilePersistence(directory: directory)
        XCTAssertNil(reader.loadState())
        XCTAssertEqual(reader.loadHistory(), history)
        XCTAssertEqual(files(), ["history.json"])
    }

    // MARK: - Round trip

    func testStateRoundTrip() {
        let state = sampleState()
        FilePersistence(directory: directory).saveState(state)

        let loaded = FilePersistence(directory: directory).loadState()

        XCTAssertEqual(loaded, state)
        XCTAssertEqual(loaded?.activeSession?.currentPosition, state.activeSession?.currentPosition)
        XCTAssertEqual(loaded?.activeSession?.exercises.map(\.updatesPlan), state.activeSession?.exercises.map(\.updatesPlan))
        XCTAssertEqual(loaded?.schemaVersion, PersistedState.currentSchemaVersion)
    }

    func testHistoryRoundTripKeepsOrderAndValues() {
        let history = sampleHistory()
        FilePersistence(directory: directory).saveHistory(history)

        let loaded = FilePersistence(directory: directory).loadHistory()

        XCTAssertEqual(loaded, history)
        XCTAssertEqual(loaded.map(\.id), history.map(\.id))
        XCTAssertEqual(loaded.first?.exercises.first?.sets.map(\.weight), [100, 102.5, 102.5])
        XCTAssertEqual(loaded.first?.exercises.first?.sets.map(\.isDone), [true, true, false])
    }

    func testEmptyValuesRoundTrip() {
        let persistence = FilePersistence(directory: directory)
        persistence.saveState(PersistedState())
        persistence.saveHistory([])

        XCTAssertEqual(persistence.loadState(), PersistedState())
        XCTAssertEqual(persistence.loadHistory(), [])
        XCTAssertEqual(files(), ["history.json", "state.json"])
    }

    func testSavingAgainReplacesTheFile() {
        let persistence = FilePersistence(directory: directory)
        persistence.saveState(sampleState())
        persistence.saveState(PersistedState(profile: UserProfile(gender: .male)))

        XCTAssertEqual(persistence.loadState(), PersistedState(profile: UserProfile(gender: .male)))
        XCTAssertEqual(files(), ["state.json"], "No temporary or backup files are left behind")
    }

    func testFilesAreReadableJSON() throws {
        let persistence = FilePersistence(directory: directory)
        persistence.saveState(sampleState())
        persistence.saveHistory(sampleHistory())

        let state = try JSONSerialization.jsonObject(with: Data(contentsOf: stateURL)) as? [String: Any]
        XCTAssertEqual(state?["schemaVersion"] as? Int, 1)
        XCTAssertNotNil(state?["profile"])
        let history = try JSONSerialization.jsonObject(with: Data(contentsOf: historyURL)) as? [Any]
        XCTAssertEqual(history?.count, 2)
    }

    // MARK: - A whole store on files

    func testStoreSurvivesRelaunchOnFiles() throws {
        let clock = TestClock()
        let store = AppStore(persistence: FilePersistence(directory: directory), now: { clock.now })
        store.completeOnboarding(UserProfile(gender: .female, weightKg: 58, heightCm: 166))
        let own = try XCTUnwrap(store.createCustomExercise(name: "Жим в хаммере", muscle: .chest, equipment: .machine))
        let legs = store.createWorkout(name: "Тренировка ног", exerciseIDs: [Ex.squat, Ex.legPress, own.id])
        store.setPlan(Ex.squat, to: [spec(80, 8), spec(90, 6), spec(100, 4)])

        // A finished workout…
        store.startSession(workoutID: legs.id)
        let squat = try XCTUnwrap(store.activeSession?.exercises.first)
        store.updateSessionSet(exerciseID: squat.id, setID: squat.sets[2].id, weight: 102.5)
        store.completeAll(clock: clock)
        clock.advance(30)
        XCTAssertNotNil(store.finishSession())

        // …and one that is still running when the app is killed.
        clock.advance(86_400)
        store.startSession(workoutID: legs.id)
        store.complete(4, clock: clock)
        store.undoLastSet()

        let relaunched = AppStore(persistence: FilePersistence(directory: directory), now: { clock.now })

        XCTAssertEqual(relaunched.profile, store.profile)
        XCTAssertEqual(relaunched.customExercises, store.customExercises)
        XCTAssertEqual(relaunched.plans, store.plans)
        XCTAssertEqual(relaunched.workouts, store.workouts)
        XCTAssertEqual(relaunched.history, store.history)
        XCTAssertEqual(relaunched.activeSession, store.activeSession)
        XCTAssertEqual(relaunched.planSpecs(for: Ex.squat), [spec(80, 8), spec(90, 6), spec(102.5, 4)])
        XCTAssertEqual(relaunched.activeSession?.doneSets, 3)
        XCTAssertEqual(relaunched.activeSession?.currentPosition, SetPosition(exerciseIndex: 1, setIndex: 0))
        XCTAssertEqual(relaunched.stats(for: Ex.squat).bestWeight, 102.5)
        XCTAssertEqual(files(), ["history.json", "state.json"])

        // The relaunched app finishes the workout; a third launch sees both sessions.
        clock.advance(60)
        relaunched.completeCurrentSet()
        XCTAssertNotNil(relaunched.finishSession())
        let third = AppStore(persistence: FilePersistence(directory: directory), now: { clock.now })
        XCTAssertNil(third.activeSession)
        XCTAssertEqual(third.history.count, 2)
        XCTAssertEqual(third.history, relaunched.history)
        XCTAssertEqual(third.workout(legs.id)?.lastPerformedAt, clock.now)
    }

    // MARK: - Corrupt files

    func testCorruptStateIsMovedAsideAndTheStoreStartsClean() throws {
        let garbage = "{ this is not json"
        try write(garbage, to: stateURL)
        FilePersistence(directory: directory).saveHistory(sampleHistory())

        let store = AppStore(persistence: FilePersistence(directory: directory))

        XCTAssertFalse(store.isOnboarded, "Unreadable state: start from onboarding")
        XCTAssertTrue(store.workouts.isEmpty)
        XCTAssertNil(store.activeSession)
        XCTAssertEqual(store.history.count, 2, "The readable history is kept")

        XCTAssertFalse(fileManager.fileExists(atPath: stateURL.path), "The corrupt file is moved away")
        let backups = files().filter { $0.hasPrefix("state.corrupt-") && $0.hasSuffix(".json") }
        XCTAssertEqual(backups.count, 1, "Files: \(files())")
        let backupURL = directory.appendingPathComponent(try XCTUnwrap(backups.first))
        XCTAssertEqual(try String(contentsOf: backupURL, encoding: .utf8), garbage, "The user's bytes are preserved for recovery")

        // Using the app writes a fresh state file and leaves the backup alone.
        store.completeOnboarding(UserProfile(gender: .male))
        store.createWorkout(name: "Ноги", exerciseIDs: [Ex.squat])
        XCTAssertTrue(fileManager.fileExists(atPath: stateURL.path))
        XCTAssertEqual(try String(contentsOf: backupURL, encoding: .utf8), garbage)

        let relaunched = AppStore(persistence: FilePersistence(directory: directory))
        XCTAssertTrue(relaunched.isOnboarded)
        XCTAssertEqual(relaunched.workouts.map(\.name), ["Ноги"])
        XCTAssertEqual(relaunched.history.count, 2)
        XCTAssertEqual(files().filter { $0.contains("corrupt") }.count, 1)
    }

    func testStateOfTheWrongShapeIsTreatedAsCorrupt() throws {
        try write("[1, 2, 3]", to: stateURL)

        XCTAssertNil(FilePersistence(directory: directory).loadState())

        XCTAssertFalse(fileManager.fileExists(atPath: stateURL.path))
        XCTAssertEqual(files().filter { $0.hasPrefix("state.corrupt-") }.count, 1)
    }

    func testEmptyStateFileIsTreatedAsCorrupt() throws {
        try write("", to: stateURL)

        XCTAssertNil(FilePersistence(directory: directory).loadState())
        XCTAssertEqual(files().filter { $0.hasPrefix("state.corrupt-") }.count, 1)
    }

    func testCorruptHistoryIsMovedAsideAndTheStateSurvives() throws {
        let persistence = FilePersistence(directory: directory)
        persistence.saveState(sampleState())
        let garbage = "[{\"id\": 42}]"
        try write(garbage, to: historyURL)

        let store = AppStore(persistence: FilePersistence(directory: directory))

        XCTAssertTrue(store.history.isEmpty)
        XCTAssertTrue(store.isOnboarded, "The profile and workouts are still there")
        XCTAssertEqual(store.workouts.map(\.name), ["Тренировка ног", "Пустая"])
        XCTAssertNotNil(store.activeSession)
        XCTAssertFalse(fileManager.fileExists(atPath: historyURL.path))
        let backups = files().filter { $0.hasPrefix("history.corrupt-") && $0.hasSuffix(".json") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try String(contentsOf: directory.appendingPathComponent(try XCTUnwrap(backups.first)), encoding: .utf8), garbage)
    }

    func testStateWithMissingAndUnknownKeysStillLoads() throws {
        try write(#"{"profile": {"gender": "male"}, "futureKey": [1, 2], "workouts": []}"#, to: stateURL)

        let loaded = FilePersistence(directory: directory).loadState()

        XCTAssertEqual(loaded, PersistedState(profile: UserProfile(gender: .male)))
        XCTAssertTrue(fileManager.fileExists(atPath: stateURL.path), "A readable file is left in place")
        XCTAssertEqual(files(), ["state.json"])
    }
}
