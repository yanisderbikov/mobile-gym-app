import SwiftUI

/// "Новая тренировка": a name (optional — the placeholder is used when it is left empty) or a ready-made
/// template. Either way the user lands inside the new workout to add exercises.
struct HomeNewWorkoutSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    /// Frozen when the sheet opens, so the placeholder does not jump to the next number after creation.
    @State private var defaultName = ""
    /// Guards against a second tap while the sheet is closing.
    @State private var didCreate = false
    @FocusState private var isNameFocused: Bool

    private var presets: [WorkoutPreset] {
        WorkoutPresets.all.filter { !$0.homeExerciseIDs.isEmpty }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    nameSection
                    if !presets.isEmpty {
                        presetsSection
                    }
                }
                .padding(Metrics.screenPadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .gymInlineTitle("Новая тренировка")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
        }
        .tint(theme.tint)
        .preferredColorScheme(theme.colorScheme)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear {
            if defaultName.isEmpty {
                defaultName = store.defaultWorkoutName()
            }
        }
        .task {
            // Ask for the keyboard once the sheet is on its way up — an immediate request can get lost.
            try? await Task.sleep(nanoseconds: 350_000_000)
            if !Task.isCancelled, !didCreate {
                isNameFocused = true
            }
        }
    }

    // MARK: - Sections

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Название")

            TextField("", text: $name, prompt: Text(defaultName).foregroundStyle(theme.textTertiary))
                .font(.title3.weight(.semibold))
                .foregroundStyle(theme.textPrimary)
                .tint(theme.tint)
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isNameFocused)
                .onSubmit(createEmpty)
                .onChange(of: name) { _, newValue in
                    if newValue.count > Limits.maxNameLength {
                        name = String(newValue.prefix(Limits.maxNameLength))
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: Metrics.primaryButtonHeight)
                .background(theme.surfaceRaised, in: fieldShape)
                .overlay(
                    fieldShape
                        .strokeBorder(
                            isNameFocused ? theme.strokeStrong : theme.stroke,
                            lineWidth: isNameFocused ? 2 : 1
                        )
                        .allowsHitTesting(false)
                )
                .contentShape(fieldShape)
                .onTapGesture { isNameFocused = true }
                .accessibilityLabel("Название тренировки")

            Button("Создать", action: createEmpty)
                .buttonStyle(PrimaryButtonStyle())

            Text("Упражнения добавишь на следующем шаге.")
                .font(.footnote)
                .foregroundStyle(theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            SectionTitle("Готовые шаблоны")

            ForEach(presets) { preset in
                Button {
                    create(from: preset)
                } label: {
                    HomePresetCard(preset: preset)
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityHint("Создать тренировку по шаблону")
            }
        }
    }

    private var fieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
    }

    // MARK: - Actions

    private func createEmpty() {
        guard !didCreate else { return }
        // An empty name falls back to the placeholder ("Тренировка 3") inside the store.
        finish(with: store.createWorkout(name: name))
    }

    /// A typed name wins over the template's own name.
    private func create(from preset: WorkoutPreset) {
        guard !didCreate else { return }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(with: store.createWorkout(
            name: typed.isEmpty ? preset.name : typed,
            exerciseIDs: preset.homeExerciseIDs
        ))
    }

    private func finish(with workout: Workout) {
        didCreate = true
        isNameFocused = false
        Haptics.success()
        dismiss()
        router.selectedTab = .workouts
        router.draftWorkoutID = workout.id
        router.workoutsPath.append(.workout(workout.id))
    }
}
