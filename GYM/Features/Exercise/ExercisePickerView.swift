import SwiftUI

enum ExercisePickerMode: Hashable {
    /// Pick one or more exercises to add. `excluded` ids are already present and cannot be picked.
    case add(excluded: Set<String>)
    /// Pick exactly one replacement for exercise `from`. Only good replacements are listed at first.
    case swap(from: String, excluded: Set<String>)
}

/// Exercise picker. Present it in a `.sheet`; it brings its own NavigationStack and dismisses itself
/// after calling `onPick` with the chosen exercise ids (never empty).
struct ExercisePickerView: View {
    let mode: ExercisePickerMode
    let onPick: ([String]) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var filter: MuscleGroup?
    /// Chosen exercise ids in the order they were tapped (`.add` mode).
    @State private var selection: [String] = []
    @State private var createDraft: ExerciseCreateDraft?
    /// `.swap` mode: the user asked for the whole catalog instead of the suggestions.
    @State private var showsAll = false

    var body: some View {
        NavigationStack {
            list
                .gymInlineTitle(title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") { dismiss() }
                    }
                }
                .toolbarBackground(theme.background, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .searchable(
                    text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text("Поиск упражнения")
                )
                .autocorrectionDisabled()
                .navigationDestination(item: $createDraft) { draft in
                    ExerciseCreateForm(draft: draft, blocked: blocked) { result in
                        create(result)
                    }
                }
        }
        .tint(theme.tint)
        .preferredColorScheme(theme.colorScheme)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        // A swipe must not silently throw away a selection; "Отмена" stays available.
        .interactiveDismissDisabled(!selection.isEmpty)
    }

    // MARK: - Mode

    private var isAddMode: Bool {
        if case .add = mode { return true }
        return false
    }

    private var title: String {
        isAddMode ? "Упражнения" : "Замена"
    }

    /// The exercise being replaced (`.swap` mode).
    private var swapSourceID: String? {
        if case .swap(let from, _) = mode { return from }
        return nil
    }

    /// Ids that are shown dimmed and cannot be picked.
    private var blocked: Set<String> {
        switch mode {
        case .add(let excluded): return excluded
        case .swap(let from, let excluded): return excluded.union([from])
        }
    }

    // MARK: - Data

    /// Everything that can be listed: the catalog and the user's exercises, minus the one being replaced.
    private var candidates: [ExerciseDef] {
        let all = store.allExercises
        guard let swapSourceID else { return all }
        return all.filter { $0.id != swapSourceID }
    }

    private var tokens: [String] { ExerciseText.searchTokens(query) }

    private func visible(_ exercises: [ExerciseDef], tokens: [String]) -> [ExerciseDef] {
        exercises.filter { exercise in
            (filter == nil || exercise.muscle == filter) && ExerciseText.matches(exercise, tokens: tokens)
        }
    }

    private func makeSections(candidates: [ExerciseDef], tokens: [String]) -> [ExercisePickerSection] {
        var sections: [ExercisePickerSection] = []
        switch mode {
        case .add:
            if tokens.isEmpty && filter == nil {
                let byID = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let recent = store.recentExerciseIDs(limit: 8 + blocked.count)
                    .filter { !blocked.contains($0) }.prefix(8).compactMap { byID[$0] }
                if !recent.isEmpty {
                    sections.append(ExercisePickerSection(id: "recent", title: "Недавние", exercises: recent))
                }
            }
            for group in MuscleGroup.allCases {
                let exercises = ExerciseText.sortedByName(
                    visible(candidates.filter { $0.muscle == group }, tokens: tokens)
                )
                if !exercises.isEmpty {
                    sections.append(ExercisePickerSection(id: "muscle-\(group.rawValue)", title: group.title, exercises: exercises))
                }
            }
        case .swap(let from, let excluded):
            let suggested = store.replacements(for: from, excluding: excluded)
            let similar = visible(suggested.similar, tokens: tokens)
            let sameMuscles = visible(suggested.sameMuscles, tokens: tokens)
            if !similar.isEmpty {
                sections.append(ExercisePickerSection(id: "similar", title: "Похожее движение", exercises: similar))
            }
            if !sameMuscles.isEmpty {
                sections.append(ExercisePickerSection(id: "muscles", title: "На те же мышцы", exercises: sameMuscles))
            }
            // The search looks everywhere: whoever types a name knows what they want.
            if showsAll || !tokens.isEmpty || filter != nil || suggested.all.isEmpty {
                let shown = Set((similar + sameMuscles).map(\.id))
                let others = ExerciseText.sortedByName(visible(candidates.filter { !shown.contains($0.id) }, tokens: tokens))
                if !others.isEmpty {
                    let title = shown.isEmpty ? "Все упражнения" : "Другие упражнения"
                    sections.append(ExercisePickerSection(id: "others", title: title, exercises: others))
                }
            }
        }
        return sections
    }

    /// The short list of replacements: no filters, nothing else to look through between two sets.
    private var isShortList: Bool {
        guard let swapSourceID, case .swap(_, let excluded) = mode else { return false }
        return !showsAll && tokens.isEmpty && filter == nil && !store.replacements(for: swapSourceID, excluding: excluded).all.isEmpty
    }

    /// Muscle groups that have at least one exercise, in the canonical order.
    private func muscleGroups(in candidates: [ExerciseDef]) -> [MuscleGroup] {
        let present = Set(candidates.map(\.muscle))
        return MuscleGroup.allCases.filter { present.contains($0) }
    }

    private func swapCaption(sourceID: String) -> String {
        "Чем заменить «\(store.exercise(sourceID).name)», если место занято"
    }

    /// Makes the main rule of the app visible: the exercise comes back with what was remembered.
    private func rememberedLine(for exercise: ExerciseDef, performed: Set<String>) -> String? {
        guard store.hasPlan(for: exercise.id) else { return nil }
        let specs = store.planSpecs(for: exercise.id)
        let style = store.style(for: exercise.id)
        let summary = style.options.isComplex ? "комплекс" : ExerciseText.planSummary(specs, style)
        // Never performed: only worth showing when the plan was set up by hand.
        guard performed.contains(exercise.id) || specs != AppStore.defaultPlanSpecs else { return nil }
        return "запомнено: \(summary)"
    }

    // MARK: - List

    private var list: some View {
        let candidates = self.candidates
        let tokens = self.tokens
        let sections = makeSections(candidates: candidates, tokens: tokens)
        let performed = Set(store.performedExerciseIDs())
        let blocked = self.blocked
        let isShortList = self.isShortList

        return List {
            if sections.isEmpty {
                emptyState
                    .gymListRow()
            } else {
                if tokens.isEmpty, let swapSourceID {
                    Text(swapCaption(sourceID: swapSourceID))
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                        .gymListRow()
                }
                if !isShortList {
                    createRow
                        .gymListRow()
                }
                ForEach(sections) { section in
                    SectionTitle(section.title)
                        .padding(.top, 10)
                        .gymListRow()
                    ForEach(section.items) { item in
                        row(item.exercise, isBlocked: blocked.contains(item.exercise.id), performed: performed)
                            .gymListRow()
                    }
                }
                if isShortList {
                    Button("Показать все упражнения") {
                        Haptics.light()
                        withAnimation(.easeInOut(duration: 0.2)) { showsAll = true }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.top, 10)
                    .gymListRow()
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.bottom, 16, for: .scrollContent)
        .screenBackground()
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isShortList {
                chipsBar(groups: muscleGroups(in: candidates))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isAddMode {
                ExerciseBottomBar {
                    Button(selection.isEmpty ? "Добавить" : "Добавить (\(selection.count))") {
                        confirmSelection()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .monospacedDigit()
                    .disabled(selection.isEmpty)
                }
            }
        }
    }

    private func row(_ exercise: ExerciseDef, isBlocked: Bool, performed: Set<String>) -> some View {
        ExercisePickerRow(
            exercise: exercise,
            meta: ExerciseText.meta(exercise, isComplex: store.options(for: exercise.id).isComplex),
            remembered: isBlocked ? nil : rememberedLine(for: exercise, performed: performed),
            isBlocked: isBlocked,
            isSelected: selection.contains(exercise.id),
            isMultiSelect: isAddMode
        ) {
            tap(exercise)
        }
    }

    /// Filter by muscle group. Pinned under the search field so it is always at hand.
    private func chipsBar(groups: [MuscleGroup]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ExerciseChip(title: "Все", isSelected: filter == nil) {
                    filter = nil
                }
                ForEach(groups) { group in
                    ExerciseChip(title: group.title, isSelected: filter == group) {
                        filter = group
                    }
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
        }
        .padding(.vertical, 4)
        .background(theme.background)
    }

    private var createRow: some View {
        Button {
            openCreate()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.tint)
                    .frame(width: 32, height: 32)
                    .background(theme.accentSoft, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Создать своё упражнение")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text("Если нужного нет в списке")
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .gymCard(padding: 14)
        }
        .buttonStyle(CardButtonStyle())
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            EmptyStateView(
                systemImage: "magnifyingglass",
                title: "Ничего не нашлось",
                message: emptyMessage,
                actionTitle: "Создать своё упражнение",
                action: { openCreate() }
            )
            if filter != nil {
                Button("Искать во всех группах") {
                    filter = nil
                }
                .buttonStyle(SecondaryButtonStyle())
                .padding(.horizontal, 32)
            }
        }
        .padding(.top, 28)
        .padding(.bottom, 12)
    }

    private var emptyMessage: String {
        let name = ExerciseText.cleanName(query)
        var lines: [String] = []
        if let filter {
            lines.append(name.isEmpty
                         ? "В группе «\(filter.title)» ничего нет."
                         : "В группе «\(filter.title)» нет «\(name)».")
        } else if !name.isEmpty {
            lines.append("«\(name)» нет в списке.")
        }
        lines.append("Создай своё упражнение — оно сохранится на телефоне.")
        return lines.joined(separator: " ")
    }

    // MARK: - Actions

    private func tap(_ exercise: ExerciseDef) {
        guard !blocked.contains(exercise.id) else { return }
        Haptics.light()
        switch mode {
        case .add:
            if let index = selection.firstIndex(of: exercise.id) {
                selection.remove(at: index)
            } else {
                selection.append(exercise.id)
            }
        case .swap:
            onPick([exercise.id])
            dismiss()
        }
    }

    private func confirmSelection() {
        let picked = selection.filter { !blocked.contains($0) }
        guard !picked.isEmpty else { return }
        Haptics.light()
        onPick(picked)
        dismiss()
    }

    /// Opens the form pre-filled with what the user was searching for.
    private func openCreate() {
        let source = swapSourceID.map { store.exercise($0) }
        createDraft = ExerciseCreateDraft(
            name: ExerciseText.cleanName(query),
            muscle: filter ?? source?.muscle ?? .other,
            equipment: source?.equipment ?? .other,
            options: ExerciseOptions()
        )
    }

    private func create(_ draft: ExerciseCreateDraft) {
        let existed = store.allExercises.contains { ExerciseText.isSameName($0.name, draft.name) }
        guard let exercise = store.createCustomExercise(name: draft.name, muscle: draft.muscle, equipment: draft.equipment) else {
            return
        }
        if blocked.contains(exercise.id) {
            // Already in the workout: go back and show it in the list instead.
            createDraft = nil
            filter = nil
            query = exercise.name
            return
        }
        // An exercise that already existed keeps the way it is recorded.
        if exercise.isCustom, !existed {
            store.setPerSide(draft.options.perSide, for: exercise.id)
            store.setComplex(draft.options.isComplex, for: exercise.id)
        }
        Haptics.success()
        switch mode {
        case .add:
            if !selection.contains(exercise.id) {
                selection.append(exercise.id)
            }
            // Back to the full list, where the new exercise is already ticked.
            createDraft = nil
            filter = nil
            query = ""
        case .swap:
            onPick([exercise.id])
            dismiss()
        }
    }
}

// MARK: - Sections

private struct ExercisePickerSection: Identifiable {
    struct Item: Identifiable {
        /// Unique across the list: an exercise may show up both in "Недавние" and in its muscle group.
        let id: String
        let exercise: ExerciseDef
    }

    let id: String
    let title: String
    let items: [Item]

    init(id: String, title: String, exercises: [ExerciseDef]) {
        self.id = id
        self.title = title
        self.items = exercises.map { Item(id: "\(id)/\($0.id)", exercise: $0) }
    }
}

// MARK: - Row

private struct ExercisePickerRow: View {
    let exercise: ExerciseDef
    /// "Ноги · Штанга".
    let meta: String
    /// "запомнено: 60 кг × 8 · 3 подхода", when there is something remembered.
    let remembered: String?
    let isBlocked: Bool
    let isSelected: Bool
    let isMultiSelect: Bool
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(meta)
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                    if isBlocked {
                        Text("уже в тренировке")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    } else if let remembered {
                        Text(remembered)
                            .font(.footnote.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(theme.tint)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                indicator
            }
            .frame(minHeight: 36)
            .gymCard(highlighted: isSelected, padding: 14)
        }
        .buttonStyle(CardButtonStyle())
        .disabled(isBlocked)
        .opacity(isBlocked ? 0.45 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var indicator: some View {
        if isBlocked {
            EmptyView()
        } else if isMultiSelect {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(isSelected ? theme.tint : theme.textTertiary)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.textTertiary)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        }
    }
}
