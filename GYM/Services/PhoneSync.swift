import WidgetKit
import ActivityKit
import UIKit

@MainActor
final class PhoneSync {
    private let link = WorkoutLink()
    private let store: AppStore
    private var scheduled = false
    private var activityTask: Task<Void, Never>?

    init(store: AppStore) {
        self.store = store
        store.onChange = { [weak self] in self?.schedule() }
        link.receivePulse = { [weak self] id, bpm, date in
            guard let self, self.store.activeSession?.id == id else { return }
            self.store.watchPulse = (id, bpm, date)
        }
        link.refresh = { [weak self] in self?.schedule() }
        link.receive = { [weak self] data in
            guard let queue = try? PropertyListDecoder().decode(WatchQueue.self, from: data) else { return }
            self?.store.receive(queue)
            self?.schedule()
        }
        link.activate()
        schedule()
    }

    func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async {
            self.scheduled = false
            self.publish()
        }
    }

    private func publish() {
        let defaults = UserDefaults.standard
        let revision = defaults.integer(forKey: "watchRevision") + 1
        defaults.set(revision, forKey: "watchRevision")
        var snapshot = WatchSnapshot(revision: revision, receipts: store.watchReceipts, active: store.activeSession)
        snapshot.plans = store.workouts.filter { !$0.entries.isEmpty }.map {
            WatchPlan(id: $0.id, name: $0.name, exercises: $0.entries.map(\.exerciseID), restSeconds: $0.restDuration)
        }
        var ids = Set(snapshot.plans.flatMap(\.exercises))
        ids.formUnion(snapshot.active?.exercises.map(\.exerciseID) ?? [])
        for id in ids {
            snapshot.names[id] = store.exercise(id).name
            snapshot.targets[id] = store.planSpecs(for: id)
        }
        for session in store.history {
            if ids.isEmpty { break }
            for exercise in session.exercises where exercise.isStarted && ids.remove(exercise.exerciseID) != nil {
                snapshot.previous[exercise.exerciseID] = exercise.sets.map { $0.isDone ? $0.spec : nil }
            }
        }
        link.send(snapshot)
        let previous = activityTask
        activityTask = Task {
            await previous?.value
            await self.updateActivity()
        }
    }

    private func updateActivity() async {
        let session = store.activeSession
        defer { WidgetCenter.shared.reloadTimelines(ofKind: "GymHome") }
        for activity in Activity<WorkoutActivity>.activities where activity.attributes.sessionID != session?.id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard let session, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = WorkoutActivity.ContentState(
            name: session.currentExercise.map { store.exercise($0.exerciseID).name } ?? "Все подходы выполнены",
            weight: session.currentSet?.weight, reps: session.currentSet?.reps,
            done: session.doneSets, total: session.totalSets,
            restEnd: session.restEnd(seconds: session.workoutID.flatMap { store.workout($0)?.restDuration } ?? 120)
        )
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity = Activity<WorkoutActivity>.activities.first(where: { $0.attributes.sessionID == session.id }) {
            await activity.update(content)
        } else if UIApplication.shared.applicationState == .active {
            do {
                _ = try Activity.request(attributes: WorkoutActivity(sessionID: session.id, started: session.startedAt), content: content)
            } catch { print("GYM Live Activity: \(error)") }
        }
    }
}
