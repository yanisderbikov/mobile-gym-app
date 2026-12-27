import SwiftUI

private struct Cache: Codable {
    var snapshot = WatchSnapshot()
    var queue = WatchQueue()
}

@Observable
final class WatchStore {
    private let link = WorkoutLink()
    private var cache: Cache
    /// The value being dialled with the crown. It becomes one command when the crown stops: passing other values
    /// on the way must not drag the sets that already have them.
    private var draft: (id: UUID, weight: Double?, reps: Int?)?
    private var draftCommit: Task<Void, Never>?
    private(set) var state: WatchSnapshot

    init() {
        let saved = UserDefaults.standard.data(forKey: "watchCache")
        let initial = saved.flatMap { try? PropertyListDecoder().decode(Cache.self, from: $0) } ?? Cache()
        cache = initial
        state = initial.queue.projected(initial.snapshot)
        link.receive = { [weak self] data in self?.receive(data) }
        link.refresh = { [weak self] in self?.refresh() }
        link.activate()
    }

    func sendPulse(_ bpm: Int, at date: Date) {
        guard let id = state.active?.id else { return }
        link.sendPulse(sessionID: id, bpm: bpm, date: date)
    }

    func refresh() {
        link.send(cache.queue)
    }

    func dial(_ setID: UUID, weight: Double? = nil, reps: Int? = nil) {
        if draft?.id != setID { commitDraft() }
        draft = (setID, weight ?? draft?.weight, reps ?? draft?.reps)
        project()
        draftCommit?.cancel()
        draftCommit = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self?.commitDraft() }
        }
    }

    func commitDraft() {
        draftCommit?.cancel()
        guard let value = draft else { return }
        draft = nil
        enqueue(.edit(value.id, weight: value.weight, reps: value.reps, follows: true))
    }

    func perform(_ action: WatchAction) {
        commitDraft()
        enqueue(action)
    }

    private func enqueue(_ action: WatchAction) {
        let id: UUID
        if case .start(let session) = action { id = session.id }
        else if case .restDuration(let planID, _) = action { id = planID }
        else if let session = state.active { id = session.id }
        else { return }
        cache.queue.append(action, sessionID: id)
        persist()
        refresh()
    }

    private func receive(_ data: Data) {
        guard let snapshot = try? PropertyListDecoder().decode(WatchSnapshot.self, from: data),
              snapshot.revision > cache.snapshot.revision || snapshot.storeID != cache.snapshot.storeID else { return }
        let phoneFinished = cache.snapshot.active != nil && snapshot.active == nil
        cache.snapshot = snapshot
        let ack = snapshot.receipts[cache.queue.source] ?? 0
        cache.queue.pending.removeAll { $0.sequence <= ack }
        persist()
        if phoneFinished && !cache.queue.pending.isEmpty { refresh() }
    }

    private func project() {
        var projected = cache.queue.projected(cache.snapshot)
        if let draft, var active = projected.active {
            WatchAction.edit(draft.id, weight: draft.weight, reps: draft.reps, follows: true).apply(to: &active)
            projected.active = active
        }
        state = projected
    }

    private func persist() {
        project()
        UserDefaults.standard.set(try? PropertyListEncoder().encode(cache), forKey: "watchCache")
    }
}
