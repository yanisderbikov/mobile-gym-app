import HealthKit
import WatchKit
import UserNotifications

final class Pulse: NSObject, ObservableObject, HKWorkoutSessionDelegate, UNUserNotificationCenterDelegate {
    @Published private(set) var bpm: Int?
    var onSample: ((Int, Date) -> Void)?
    /// Another app took over the measurement. Only the user may take it back: starting ours would end a workout
    /// that is being recorded there.
    private(set) var isTakenOver = false
    private let health = HKHealthStore()
    private var workout: HKWorkoutSession?
    private var query: HKAnchoredObjectQuery?
    private var sampleDate = Date.distantPast
    private let center = UNUserNotificationCenter.current()
    private let alarm = "gym.rest"
    private var deadline: Date?

    override init() {
        super.init()
        center.delegate = self
    }

    @MainActor func start() async {
        guard HKHealthStore.isHealthDataAvailable(), workout == nil else { return }
        isTakenOver = false
        let type = HKQuantityType(.heartRate)
        do {
            try await health.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [type])
            try Task.checkCancellation()
            guard workout == nil else { return }
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .traditionalStrengthTraining
            configuration.locationType = .indoor
            let session = try HKWorkoutSession(healthStore: health, configuration: configuration)
            workout = session
            session.delegate = self
            let start = Date()
            session.startActivity(with: start)
            let handler: @Sendable (HKAnchoredObjectQuery, [HKSample]?, [HKDeletedObject]?, HKQueryAnchor?, Error?) -> Void = { [weak self] query, samples, _, _, _ in
                guard let sample = samples?.last as? HKQuantitySample else { return }
                let value = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                DispatchQueue.main.async {
                    guard let self, self.query === query else { return }
                    self.bpm = Int(value.rounded())
                    self.sampleDate = sample.endDate
                    self.onSample?(Int(value.rounded()), sample.endDate)
                }
            }
            let live = HKAnchoredObjectQuery(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: nil), anchor: nil, limit: HKObjectQueryNoLimit, resultsHandler: handler)
            live.updateHandler = handler
            query = live
            health.execute(live)
        } catch { print("GYM pulse: \(error)") }
    }

    func reading(at date: Date) -> String {
        guard let bpm, date.timeIntervalSince(sampleDate) < 30 else { return "–" }
        return String(bpm)
    }

    func stop() {
        if let query { health.stop(query) }
        query = nil
        workout?.end()
        workout = nil
        bpm = nil
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        if toState == .ended { DispatchQueue.main.async { if self.workout === workoutSession { self.stop() } } }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            if (error as? HKError)?.code == .errorAnotherWorkoutSessionStarted { self.isTakenOver = true }
            if self.workout === workoutSession { self.stop() }
        }
    }

    @MainActor func schedule(_ end: Date?) async {
        deadline = end
        center.removePendingNotificationRequests(withIdentifiers: [alarm])
        guard let end, end > Date() else { return }
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) == true
        guard !Task.isCancelled, deadline == end else { return }
        let delay = max(0.1, end.timeIntervalSinceNow)
        if allowed {
            let content = UNMutableNotificationContent()
            content.title = "Отдых окончен"
            content.body = "Пора делать следующий подход"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: alarm, content: content, trigger: trigger))
                return
            } catch { print("GYM notification: \(error)") }
        }
        try? await Task.sleep(for: .seconds(delay))
        if !Task.isCancelled, deadline == end { WKInterfaceDevice.current().play(.notification) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        WKInterfaceDevice.current().play(.success)
        completionHandler([.sound])
    }
}
