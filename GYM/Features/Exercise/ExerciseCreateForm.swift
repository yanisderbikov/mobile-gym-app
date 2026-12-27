import SwiftUI

/// Starting values of the "create own exercise" form.
struct ExerciseCreateDraft: Hashable {
    var name: String
    var muscle: MuscleGroup
    var equipment: Equipment
    var options: ExerciseOptions
}

/// Small form for a user-made exercise: name, muscle group, equipment.
/// Pushed inside the picker's NavigationStack; the picker creates the exercise in `onSubmit`.
struct ExerciseCreateForm: View {
    /// Exercises that cannot be picked because the workout already has them.
    let blocked: Set<String>
    let onSubmit: (ExerciseCreateDraft) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme

    @State private var name: String
    @State private var muscle: MuscleGroup
    @State private var equipment: Equipment
    @State private var options: ExerciseOptions
    @FocusState private var isNameFocused: Bool

    init(draft: ExerciseCreateDraft, blocked: Set<String>, onSubmit: @escaping (ExerciseCreateDraft) -> Void) {
        self.blocked = blocked
        self.onSubmit = onSubmit
        _name = State(initialValue: String(draft.name.prefix(Limits.maxNameLength)))
        _muscle = State(initialValue: draft.muscle)
        _equipment = State(initialValue: draft.equipment)
        _options = State(initialValue: draft.options)
    }

    private var cleanedName: String { ExerciseText.cleanName(name) }

    /// An exercise with this name already exists: it is offered instead of making a duplicate.
    private var existing: ExerciseDef? {
        guard !cleanedName.isEmpty else { return nil }
        return store.allExercises.first { ExerciseText.isSameName($0.name, cleanedName) }
    }

    var body: some View {
        let existing = self.existing
        let isBlocked = existing.map { blocked.contains($0.id) } ?? false

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                nameSection(existing: existing, isBlocked: isBlocked)
                if existing == nil {
                    recordingSection
                    ExerciseOptionPicker(
                        title: "Группа мышц",
                        options: MuscleGroup.allCases,
                        selection: $muscle,
                        label: { $0.title }
                    )
                    // A complex has no weight, so it does not matter what it is done with.
                    if !options.isComplex {
                        VStack(alignment: .leading, spacing: 6) {
                            ExerciseOptionPicker(
                                title: "Оборудование",
                                options: Equipment.allCases,
                                selection: $equipment,
                                label: { $0.title }
                            )
                            if equipment == .bodyweight {
                                Text("Для упражнений со своим весом записывается только дополнительный вес.")
                                    .font(.footnote)
                                    .foregroundStyle(theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .gymInlineTitle("Своё упражнение")
        .toolbarBackground(theme.background, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ExerciseBottomBar {
                Button(existing == nil ? "Создать" : "Выбрать его") {
                    submit()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(cleanedName.isEmpty || isBlocked)
            }
        }
        .task {
            guard name.isEmpty else { return }
            // Let the push animation finish before asking for the keyboard.
            try? await Task.sleep(for: .milliseconds(450))
            isNameFocused = true
        }
    }

    private var recordingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Как записывать")
            ExerciseModePicker(isComplex: options.isComplex) { options.isComplex = $0 }
            if options.isComplex {
                Text("Без весов и подходов: на тренировке просто отметишь, что комплекс сделан.")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ExerciseChip(
                    title: muscle.side.prefix(1).uppercased() + muscle.side.dropFirst(), isSelected: options.perSide
                ) { options.perSide.toggle() }
            }
        }
    }

    private func nameSection(existing: ExerciseDef?, isBlocked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Название")
            TextField(
                "",
                text: $name,
                prompt: Text("Например, жим в хаммере").foregroundStyle(theme.textTertiary)
            )
            .font(.body)
            .foregroundStyle(theme.textPrimary)
            .tint(theme.tint)
            .textInputAutocapitalization(.sentences)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($isNameFocused)
            .onSubmit { isNameFocused = false }
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .exerciseInputBox(isFocused: isNameFocused)
            .onChange(of: name) { _, newValue in
                if newValue.count > Limits.maxNameLength {
                    name = String(newValue.prefix(Limits.maxNameLength))
                }
            }
            .accessibilityLabel("Название упражнения")

            if let existing {
                Text(isBlocked
                     ? "«\(existing.name)» уже есть в тренировке."
                     : "Такое упражнение уже есть: «\(existing.name)», \(ExerciseText.meta(existing)). Возьмём его.")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(options.isComplex
                     ? "Комплекс сохранится в твоём списке упражнений."
                     : "Упражнение сохранится в твоём списке. Вес и подходы запомнятся, как у остальных.")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func submit() {
        guard !cleanedName.isEmpty else { return }
        isNameFocused = false
        onSubmit(ExerciseCreateDraft(name: cleanedName, muscle: muscle, equipment: equipment, options: options))
    }
}
