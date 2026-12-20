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
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onChange(of: store.saveFailed, initial: true) { _, failed in
                isPresented = failed && isOnTop
            }
            .alert("Не удалось сохранить данные", isPresented: $isPresented) {
                Button("Повторить") {
                    store.retrySaving()
                    // The alert closes after the tap: show it again if nothing changed.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(400))
                        isPresented = store.saveFailed && isOnTop
                    }
                }
                Button("Позже", role: .cancel) {}
            } message: {
                Text("Похоже, на iPhone закончилось место. Освободи его и не закрывай GYM: данные запишутся при следующем изменении.")
            }
    }
}
