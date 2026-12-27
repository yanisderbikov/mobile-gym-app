import SwiftUI

extension View {
    /// Tells the user that the last change did not reach the disk. Attach it to every root that can be on top:
    /// an alert cannot appear under a full-screen cover.
    func saveFailureAlert(isOnTop: Bool = true) -> some View {
        modifier(SaveFailureAlert(isOnTop: isOnTop))
    }
}

private struct SaveFailureAlert: ViewModifier {
    let isOnTop: Bool
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var isPresented = false
    @State private var snoozedUntil = Date.distantPast

    /// Every failed write, a change of what is on top and coming back to the app ask again.
    private var trigger: String { "\(store.failedSaves) \(isOnTop) \(scenePhase == .active)" }

    func body(content: Content) -> some View {
        content
            .task(id: trigger) {
                isPresented = false
                guard store.saveFailed, isOnTop, Date() >= snoozedUntil else { return }
                // An alert requested while a screen is still sliding in or a sheet is closing gets lost.
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                isPresented = store.saveFailed
            }
            .alert("Не удалось сохранить данные", isPresented: $isPresented) {
                // Still failing? Then the failed write itself brings the alert back.
                Button("Повторить") { store.retrySaving() }
                Button("Позже", role: .cancel) { snoozedUntil = Date().addingTimeInterval(10 * 60) }
            } message: {
                Text("Похоже, на iPhone закончилось место. Освободи его и не закрывай GYM: данные запишутся при следующем изменении.")
            }
    }
}
