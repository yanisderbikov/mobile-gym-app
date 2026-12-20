import SwiftUI

/// Sheet that edits a user-made exercise: name, muscle group, equipment and the user's own technique notes.
/// Also the place where the exercise can be deleted.
struct ExerciseEditSheet: View {
    let exercise: ExerciseDef
    /// Deleting is offered outside of a running workout only.
    let allowsDelete: Bool
    /// Opens with the cursor in the notes (used by "Добавить заметки").
    let focusesNotes: Bool
    /// Called after the exercise was deleted, right before the sheet closes.
    let onDeleted: () -> Void

    private enum Field: Hashable {
        case name
        case notes
    }

    private static let maxNotesLength = 600

    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var muscle: MuscleGroup
    @State private var equipment: Equipment
    @State private var notes: String
    @State private var isDeleteConfirmPresented = false
    @FocusState private var focus: Field?

    init(exercise: ExerciseDef, allowsDelete: Bool, focusesNotes: Bool, onDeleted: @escaping () -> Void) {
        self.exercise = exercise
        self.allowsDelete = allowsDelete
        self.focusesNotes = focusesNotes
        self.onDeleted = onDeleted
        _name = State(initialValue: exercise.name)
        _muscle = State(initialValue: exercise.muscle)
        _equipment = State(initialValue: exercise.equipment)
        _notes = State(initialValue: exercise.hint.joined(separator: "\n"))
    }

    private var cleanedName: String { ExerciseText.cleanName(name) }

    private var noteLines: [String] {
        notes
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Another exercise already uses this name.
    private var isNameTaken: Bool {
        guard !cleanedName.isEmpty else { return false }
        return store.allExercises.contains { $0.id != exercise.id && ExerciseText.isSameName($0.name, cleanedName) }
    }

    private var hasChanges: Bool {
        cleanedName != exercise.name
            || muscle != exercise.muscle
            || equipment != exercise.equipment
            || noteLines != exercise.hint
    }

    private var canSave: Bool { !cleanedName.isEmpty && !isNameTaken }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    nameSection
                    ExerciseOptionPicker(
                        title: "Группа мышц",
                        options: MuscleGroup.allCases,
                        selection: $muscle,
                        label: { $0.title }
                    )
                    ExerciseOptionPicker(
                        title: "Оборудование",
                        options: Equipment.allCases,
                        selection: $equipment,
                        label: { $0.title }
                    )
                    notesSection
                    if allowsDelete {
                        deleteSection
                    }
                }
                .padding(.horizontal, Metrics.screenPadding)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .keyboardBar(isActive: focus != nil) { focus = nil }
            .screenBackground()
            // Short on purpose: between "Отмена" and "Сохранить" a longer title gets truncated on a 375 pt screen.
            .gymInlineTitle("Изменить")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .interactiveDismissDisabled(hasChanges)
        .task {
            guard focusesNotes else { return }
            // Wait for the sheet to settle, otherwise the keyboard request gets lost.
            try? await Task.sleep(for: .milliseconds(450))
            focus = .notes
        }
    }

    // MARK: Sections

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Название")
            TextField(
                "",
                text: $name,
                prompt: Text("Название упражнения").foregroundStyle(theme.textTertiary)
            )
            .font(.body)
            .foregroundStyle(theme.textPrimary)
            .tint(theme.tint)
            .textInputAutocapitalization(.sentences)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($focus, equals: .name)
            .onSubmit { focus = nil }
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .exerciseInputBox(isFocused: focus == .name)
            .onChange(of: name) { _, newValue in
                if newValue.count > Limits.maxNameLength {
                    name = String(newValue.prefix(Limits.maxNameLength))
                }
            }
            .accessibilityLabel("Название упражнения")
            if isNameTaken {
                Text("Упражнение с таким названием уже есть")
                    .font(.footnote)
                    .foregroundStyle(theme.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            } else if cleanedName.isEmpty {
                Text("Название не может быть пустым")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Заметки по технике")
            ZStack(alignment: .topLeading) {
                TextEditor(text: $notes)
                    .font(.body)
                    .foregroundStyle(theme.textPrimary)
                    .tint(theme.tint)
                    .scrollContentBackground(.hidden)
                    .focused($focus, equals: .notes)
                    // Fixed: long notes scroll inside, so the line being typed never goes under the keyboard.
                    .frame(height: 148)
                    .accessibilityLabel("Заметки по технике")
                if notes.isEmpty {
                    // Hint inside the empty editor; taps go through to the editor.
                    Text("Лопатки сведены\nЛокти под 45°\nНе отрывать таз")
                        .font(.body)
                        .foregroundStyle(theme.textTertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .exerciseInputBox(isFocused: focus == .notes)
            .onChange(of: notes) { _, newValue in
                if newValue.count > Self.maxNotesLength {
                    notes = String(newValue.prefix(Self.maxNotesLength))
                }
            }
            Text("Каждая строка — отдельная подсказка.")
                .font(.footnote)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var deleteSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                focus = nil
                isDeleteConfirmPresented = true
            } label: {
                Label("Удалить упражнение", systemImage: "trash")
            }
            .buttonStyle(SecondaryButtonStyle(destructive: true))
            .confirmationDialog(
                "Удалить упражнение?",
                isPresented: $isDeleteConfirmPresented,
                titleVisibility: .visible
            ) {
                Button("Удалить", role: .destructive) { delete() }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("«\(exercise.name)» пропадёт из списка упражнений и из твоих тренировок. История останется.")
            }
        }
        .padding(.top, 4)
    }

    // MARK: Actions

    private func save() {
        guard canSave else { return }
        focus = nil
        store.updateCustomExercise(
            exercise.id,
            name: cleanedName,
            muscle: muscle,
            equipment: equipment,
            hint: noteLines
        )
        Haptics.light()
        dismiss()
    }

    private func delete() {
        store.archiveCustomExercise(exercise.id)
        Haptics.warning()
        onDeleted()
        dismiss()
    }
}
