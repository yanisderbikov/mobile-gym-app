import SwiftUI

/// First launch: step 1 — who you are (this also picks the theme, live), step 2 — optional weight and height,
/// typed in or pulled from Apple Health.
struct OnboardingView: View {
    /// Gender currently selected on the screen; the root view themes the app with it while onboarding.
    @Binding var previewGender: Gender?
    @Environment(AppStore.self) private var store
    @Environment(HealthService.self) private var health
    @Environment(\.theme) private var theme

    private enum Step: Int, CaseIterable {
        case gender
        case body
    }

    @State private var step: Step = .gender
    /// 0 = not set.
    @State private var weightKg: Double = 0
    /// 0 = not set.
    @State private var heightCm: Double = 0
    @State private var healthSyncEnabled = false
    @State private var healthResult: ProfileHealthResult?
    @State private var isLoadingHealth = false
    @State private var isFinishing = false
    @State private var didPrepare = false
    @FocusState private var focus: ProfileBodyField?

    init(previewGender: Binding<Gender?>) {
        _previewGender = previewGender
    }

    var body: some View {
        // The stack only hosts the keyboard toolbar; its own bar stays hidden.
        NavigationStack {
            VStack(spacing: 0) {
                header
                // Transition container: exactly one step is on screen at a time.
                ZStack {
                    switch step {
                    case .gender:
                        genderStep
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    case .body:
                        bodyStep
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // While a number is being typed the keyboard bar takes the place of the main button,
                // so the two never sit on top of each other.
                if focus != nil {
                    KeyboardBar(leading: ProfileBodyKeyboard.actions(focus: $focus)) { focus = nil }
                } else {
                    bottomBar
                }
            }
            .screenBackground()
            .toolbar(.hidden, for: .navigationBar)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear(perform: prepare)
    }

    /// Onboarding always starts clean, also after "Сбросить все данные": nothing preselected.
    private func prepare() {
        guard !didPrepare else { return }
        didPrepare = true
        if previewGender != nil { previewGender = nil }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 0) {
            Button(action: goBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                    .frame(width: Metrics.minTap, height: Metrics.minTap, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Назад")
            .opacity(step == .body ? 1 : 0)
            .disabled(step != .body)
            .accessibilityHidden(step != .body)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? theme.tint : theme.stroke)
                        .frame(width: 28, height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Шаг \(step.rawValue + 1) из \(Step.allCases.count)")

            Spacer(minLength: 8)

            // Balances the back button so the indicator stays centred.
            Color.clear
                .frame(width: Metrics.minTap, height: Metrics.minTap)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Metrics.screenPadding)
    }

    private func goBack() {
        guard step == .body, !isFinishing else { return }
        focus = nil
        withAnimation(.easeInOut(duration: 0.3)) { step = .gender }
    }

    // MARK: - Step 1: gender

    private var genderStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        Image(systemName: "dumbbell.fill")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .frame(width: 56, height: 56)
                            .background(theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .accessibilityHidden(true)
                        Text("GYM")
                            .font(.largeTitle.weight(.heavy))
                            .foregroundStyle(theme.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Text("Записывай тренировки и следи за прогрессом. Вес и подходы запоминаются сами.")
                        .font(.body)
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                stepTitle(
                    "Кто ты?",
                    subtitle: "От выбора зависит оформление: чёрно-белое или пастельно-розовое. Потом можно поменять в профиле."
                )

                HStack(spacing: 12) {
                    ForEach(Gender.allCases) { gender in
                        ProfileGenderCard(gender: gender, isSelected: previewGender == gender, isLarge: true) {
                            select(gender)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private func select(_ gender: Gender) {
        guard previewGender != gender else { return }
        Haptics.light()
        // The root view re-themes the whole app from this value.
        withAnimation(.easeInOut(duration: 0.3)) { previewGender = gender }
    }

    // MARK: - Step 2: weight and height

    private var bodyStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                stepTitle(
                    "Вес и рост",
                    subtitle: "Вес учитывается в упражнениях со своим весом: подтягиваниях, отжиманиях."
                )

                VStack(alignment: .leading, spacing: 10) {
                    ProfileBodyFieldsCard(
                        weightKg: weightKg,
                        heightCm: heightCm,
                        focus: $focus,
                        onWeight: { value in
                            weightKg = value
                            applyLateCommit { $0.setWeight(value) }
                        },
                        onHeight: { value in
                            heightCm = value
                            applyLateCommit { $0.setHeight(value) }
                        }
                    )
                    ProfileCaption("Можно пропустить и заполнить позже в профиле")
                }

                if health.isAvailable {
                    healthBlock
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
            // Tapping empty space closes the keyboard; buttons and fields keep their own taps.
            .contentShape(Rectangle())
            .onTapGesture {
                if focus != nil { focus = nil }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var healthBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: importFromHealth) {
                HStack(spacing: 8) {
                    if isLoadingHealth {
                        ProgressView()
                            .controlSize(.small)
                            .tint(theme.textPrimary)
                    } else {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(theme.tint)
                    }
                    Text("Взять из Apple Health")
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(isLoadingHealth || isFinishing)

            if let healthResult, !isLoadingHealth {
                ProfileStatusLine(kind: healthResult.kind, text: healthResult.message)
                    .padding(.horizontal, 4)
            }
            if healthSyncEnabled, health.canSaveWorkouts {
                ProfileCaption("Синхронизация включена: завершённые тренировки будут сохраняться в\u{00A0}Apple\u{00A0}Health. Отключить можно в профиле.")
            }
        }
    }

    private func importFromHealth() {
        guard !isLoadingHealth else { return }
        focus = nil
        isLoadingHealth = true
        Task { @MainActor in
            let granted = await health.requestAccess()
            let snapshot = granted ? await health.readBody() : .init()
            // iOS says "handled" even when everything was declined: nothing to read and nothing to write is a refusal.
            guard granted, health.canSaveWorkouts || !snapshot.isEmpty else {
                Haptics.warning()
                withAnimation(.easeInOut(duration: 0.2)) {
                    healthResult = .denied
                    isLoadingHealth = false
                }
                return
            }
            Haptics.success()
            withAnimation(.easeInOut(duration: 0.2)) {
                healthSyncEnabled = true
                if let weight = snapshot.weight { weightKg = weight.value }
                if let height = snapshot.height { heightCm = height.value }
                healthResult = ProfileHealthResult(snapshot: snapshot)
                isLoadingHealth = false
            }
        }
    }

    // MARK: - Shared pieces

    private func stepTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(theme.heading(title))
                .font(.title2.weight(.bold))
                .foregroundStyle(theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Pinned primary action. Lives in the bottom safe-area inset, so the scrolling content always ends
    /// above it and it rides on top of the keyboard instead of covering the fields.
    private var bottomBar: some View {
        Button(step == .gender ? "Дальше" : "Начать", action: primaryAction)
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isPrimaryDisabled)
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.top, 12)
            .padding(.bottom, 12)
            .background(theme.background.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(theme.stroke)
                    .frame(height: 1)
                    .accessibilityHidden(true)
            }
    }

    private var isPrimaryDisabled: Bool {
        switch step {
        case .gender: return previewGender == nil
        case .body: return previewGender == nil || isLoadingHealth || isFinishing
        }
    }

    private func primaryAction() {
        switch step {
        case .gender:
            guard previewGender != nil else { return }
            Haptics.light()
            withAnimation(.easeInOut(duration: 0.3)) { step = .body }
        case .body:
            finish()
        }
    }

    // MARK: - Finish

    private func finish() {
        guard let gender = previewGender, !isFinishing else { return }
        guard focus != nil else {
            complete(gender)
            return
        }
        // A field is still being edited: it commits its text when it loses focus, one update later.
        isFinishing = true
        focus = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 80_000_000)
            complete(gender)
        }
    }

    private func complete(_ gender: Gender) {
        guard !store.isOnboarded else { return }
        Haptics.success()
        var profile = UserProfile(gender: gender, healthSyncEnabled: healthSyncEnabled)
        if weightKg > 0 { profile.setWeight(weightKg) }
        if heightCm > 0 { profile.setHeight(heightCm) }
        store.completeOnboarding(profile)
    }

    /// Safety net: a field that commits only after the profile was created (it flushes its text when it
    /// disappears) still reaches the profile. The value is passed in, not read back from view state.
    private func applyLateCommit(_ mutate: (inout UserProfile) -> Void) {
        guard store.isOnboarded else { return }
        store.updateProfile(mutate)
    }
}
