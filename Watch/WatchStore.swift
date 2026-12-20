import SwiftUI

private struct Cache: Codable {
    var snapshot = WatchSnapshot()
    var queue = WatchQueue()
}

@Observable
final class WatchStore {
    private let link = WorkoutLink()
    private var cache: Cache
    private var pendingRefresh: Task<Void, Never>?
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
        pendingRefresh?.cancel()
        link.send(cache.queue)
    }

    func perform(_ action: WatchAction) {
        let id: UUID
        if case .start(let session) = action { id = session.id }
        else if case .restDuration(let planID, _) = action { id = planID }
        else if let session = state.active { id = session.id }
        else { return }
        cache.queue.append(action, sessionID: id)
        persist()
        // Crown changes arrive faster than WatchConnectivity can deliver them.
        if case .edit = action {
            pendingRefresh?.cancel()
            pendingRefresh = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                if !Task.isCancelled { self?.refresh() }
            }
        } else {
            refresh()
        }
    }

    private func receive(_ data: Data) {
        guard let snapshot = try? PropertyListDecoder().decode(WatchSnapshot.self, from: data),
              snapshot.revision > cache.snapshot.revision else { return }
        let phoneFinished = cache.snapshot.active != nil && snapshot.active == nil
        cache.snapshot = snapshot
        let ack = snapshot.receipts[cache.queue.source] ?? 0
        cache.queue.pending.removeAll { $0.sequence <= ack }
        persist()
        if phoneFinished && !cache.queue.pending.isEmpty { refresh() }
    }

    private func persist() {
        state = cache.queue.projected(cache.snapshot)
        UserDefaults.standard.set(try? PropertyListEncoder().encode(cache), forKey: "watchCache")
    }
}
