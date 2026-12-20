import Foundation
import HealthKit
import Observation

/// Apple Health bridge: reads sex, weight and height for the profile and saves finished workouts.
///
/// The service never throws and never blocks the caller for long: every failure (Health unavailable,
/// no permission, locked device, slow database) simply yields "nothing". It contains no UI code.
@Observable
final class HealthService {
    /// Body data read from Apple Health. Any field may be missing.
    struct BodySnapshot: Equatable {
        var gender: Gender?
        var weightKg: Double?
        var heightCm: Double?

        var isEmpty: Bool { gender == nil && weightKg == nil && heightCm == nil }
    }

    /// The one store of the app. Creating it is cheap and allowed even when Health is unavailable;
    /// every use below is guarded by `isAvailable`.
    @ObservationIgnored private let healthStore = HKHealthStore()

    /// Upper bounds of plausible values, the same as the manual inputs accept.
    private static let maxWeightKg: Double = 400
    private static let maxHeightCm: Double = 260
    /// A sample query that did not answer within this time is abandoned.
    private static let queryTimeout: TimeInterval = 5

    private static var readTypes: Set<HKObjectType> {
        [
            HKQuantityType(.bodyMass),
            HKQuantityType(.height),
            HKCharacteristicType(.biologicalSex),
        ]
    }

    private static var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType()]
    }

    /// `false` on devices without Health (e.g. iPad without the Health app).
    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Asks for permission to read sex, weight and height and to save workouts.
    /// Returns `false` when Health is unavailable or the request failed. (iOS never reveals whether
    /// *read* access was granted, so `true` only means the sheet was handled.)
    func requestAccess() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await healthStore.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
            return true
        } catch {
            return false
        }
    }

    /// Latest sex, weight and height. Returns an empty snapshot when nothing is readable.
    func readBody() async -> BodySnapshot {
        guard isAvailable else { return BodySnapshot() }

        async let latestWeight = latestQuantity(.bodyMass, unit: .gramUnit(with: .kilo))
        async let latestHeight = latestQuantity(.height, unit: .meterUnit(with: .centi))

        var snapshot = BodySnapshot()
        snapshot.gender = biologicalGender()
        if let kilograms = await latestWeight {
            // 0.1 kg precision, like bathroom scales.
            snapshot.weightKg = min((kilograms * 10).rounded() / 10, Self.maxWeightKg)
        }
        if let centimetres = await latestHeight {
            snapshot.heightCm = min(centimetres.rounded(), Self.maxHeightCm)
        }
        return snapshot
    }

    /// Saves a finished session as a strength-training workout. Never throws; failures are ignored.
    func saveWorkout(_ session: WorkoutSession) async {
        guard isAvailable, let finishedAt = session.finishedAt, finishedAt > session.startedAt else { return }
        guard healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor

        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: session.startedAt)
            try await builder.addMetadata([
                HKMetadataKeyExternalUUID: session.id.uuidString,
                HKMetadataKeyIndoorWorkout: true,
            ])
            try await builder.endCollection(at: finishedAt)
            _ = try await builder.finishWorkout()
        } catch {
            // Nothing is shown to the user: the workout is already safely stored in the app itself.
            builder.discardWorkout()
        }
    }

    // MARK: - Reading

    /// Sex from the Health profile; `nil` when it is not set, is "other", or access was not granted.
    private func biologicalGender() -> Gender? {
        guard let sex = try? healthStore.biologicalSex().biologicalSex else { return nil }
        switch sex {
        case .male: return .male
        case .female: return .female
        default: return nil
        }
    }

    /// Most recent sample of a quantity type, or `nil` when there is none, access is denied,
    /// the query failed, or it timed out.
    private func latestQuantity(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        let store = healthStore
        let timeout = Self.queryTimeout
        let value: Double? = await withCheckedContinuation { (continuation: CheckedContinuation<Double?, Never>) in
            let gate = HealthOneShot(continuation)
            let newestFirst = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let query = HKSampleQuery(
                sampleType: HKQuantityType(identifier),
                predicate: nil,
                limit: 1,
                sortDescriptors: [newestFirst]
            ) { _, samples, _ in
                let sample = samples?.first as? HKQuantitySample
                gate.resume(sample?.quantity.doubleValue(for: unit))
            }
            store.execute(query)
            // HealthKit normally answers within milliseconds; the timeout only guarantees we never hang.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                if gate.resume(nil) {
                    store.stop(query)
                }
            }
        }
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }
}

/// Resumes a continuation exactly once, whichever of the competing callbacks comes first.
private final class HealthOneShot<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?

    init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = continuation
    }

    /// Returns `true` when this call was the one that resumed the continuation.
    @discardableResult
    func resume(_ value: Value) -> Bool {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        guard let pending else { return false }
        pending.resume(returning: value)
        return true
    }
}
