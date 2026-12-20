import SwiftUI

// Dialogs shared by the home list and the workout screen: both can rename and delete a workout.

extension View {
    /// Alert with a text field for the new workout name. Put the current name into `text` before presenting.
    func workoutRenameAlert(
        isPresented: Binding<Bool>,
        text: Binding<String>,
        onSave: @escaping (String) -> Void
    ) -> some View {
        modifier(WorkoutRenameAlertModifier(isPresented: isPresented, text: text, onSave: onSave))
    }

    /// Confirmation before a workout template is deleted.
    func workoutDeleteDialog(
        isPresented: Binding<Bool>,
        workoutName: String,
        onDelete: @escaping () -> Void
    ) -> some View {
        modifier(WorkoutDeleteDialogModifier(isPresented: isPresented, workoutName: workoutName, onDelete: onDelete))
    }
}

private struct WorkoutRenameAlertModifier: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var text: String
    let onSave: (String) -> Void

    private var isNameEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func body(content: Content) -> some View {
        content
            .alert("Переименовать тренировку", isPresented: $isPresented) {
                TextField("Название", text: $text)
                    .textInputAutocapitalization(.sentences)
                    .autocorrectionDisabled()
                Button("Отмена", role: .cancel) {}
                Button("Сохранить") { onSave(text) }
                    .disabled(isNameEmpty)
            }
            .onChange(of: text) { _, newValue in
                if newValue.count > Limits.maxNameLength {
                    text = String(newValue.prefix(Limits.maxNameLength))
                }
            }
    }
}

private struct WorkoutDeleteDialogModifier: ViewModifier {
    @Binding var isPresented: Bool
    let workoutName: String
    let onDelete: () -> Void

    private var title: String {
        workoutName.isEmpty ? "Удалить тренировку?" : "Удалить тренировку «\(workoutName)»?"
    }

    func body(content: Content) -> some View {
        content
            .confirmationDialog(title, isPresented: $isPresented, titleVisibility: .visible) {
                Button("Удалить", role: .destructive, action: onDelete)
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("История выполненных тренировок сохранится.")
            }
    }
}
