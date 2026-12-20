import SwiftUI

/// Profile and settings: theme (gender), body metrics, Apple Health sync and data reset.
/// Pushed with `Route.profile` inside the workouts navigation stack.
struct ProfileView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(HealthService.self) private var health
    @Environment(\.theme) private var theme
    /// Read below so that a permission changed in the Health app shows up after coming back.
    @Environment(\.scenePhase) private var scenePhase

    @FocusState private var focus: ProfileBodyField?
    /// Optimistic state of the Health switch while the permission request is running.
    @State private var pendingHealthSync: Bool?
    @State private var healthResult: ProfileHealthResult?
    @State private var isResetDialogPresented = false

    init() {}

    var body: some View {
        Group {
            if let profile = store.profile {
                content(profile)
            } else {
                // The profile was just erased: the root view is already switching to onboarding.
                Color.clear
                    .accessibilityHidden(true)
            }
        }
        .screenBackground()
        .gymInlineTitle("Профиль")
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func content(_ profile: UserProfile) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                appearanceSection(profile)
                bodySection(profile)
                healthSection(profile)
                dataSection(profile)
                footer
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.top, 12)
            .padding(.bottom, 24)
            // Tapping empty space closes the keyboard; buttons and fields keep their own taps.
            .contentShape(Rectangle())
            .onTapGesture {
                if focus != nil { focus = nil }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardBar(isActive: focus != nil, leading: ProfileBodyKeyboard.actions(focus: $focus)) {
            focus = nil
        }
    }

    // MARK: - Appearance

    private func appearanceSection(_ profile: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Оформление")
            HStack(spacing: 12) {
                ForEach(Gender.allCases) { gender in
                    ProfileGenderCard(gender: gender, isSelected: profile.gender == gender) {
                        select(gender)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            ProfileCaption("Мужская тема — чёрно-белая, женская — пастельно-розовая")
        }
    }

    private func select(_ gender: Gender) {
        guard store.profile?.gender != gender else { return }
        Haptics.light()
        withAnimation(.easeInOut(duration: 0.3)) {
            store.updateProfile { $0.gender = gender }
        }
    }

    // MARK: - Body metrics

    private func bodySection(_ profile: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Параметры")
            ProfileBodyFieldsCard(
                weightKg: profile.weightKg ?? 0,
                heightCm: profile.heightCm ?? 0,
                focus: $focus,
                onWeight: { value in
                    store.updateProfile { $0.setWeight(value) }
                },
                onHeight: { value in
                    store.updateProfile { $0.setHeight(value) }
                }
            )
            ProfileCaption(
                profile.healthSyncEnabled && health.isAvailable
                    ? "Вес учитывается в упражнениях со своим весом. Новые измерения приходят из Apple\u{00A0}Health."
                    : "Вес учитывается в упражнениях со своим весом. Чтобы убрать значение, введи 0."
            )
        }
    }

    // MARK: - Apple Health

    private var isHealthBusy: Bool { pendingHealthSync != nil }

    private func healthSection(_ profile: UserProfile) -> some View {
        let isAvailable = health.isAvailable
        _ = scenePhase
        let isOn = isAvailable && (pendingHealthSync ?? profile.healthSyncEnabled)

        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Apple Health")
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(get: { isOn }, set: { setHealthSync($0) })) {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(theme.tint)
                            .frame(width: 28)
                            .accessibilityHidden(true)
                        Text("Синхронизация с\u{00A0}Apple\u{00A0}Health")
                            .font(.body.weight(.medium))
                            .foregroundStyle(theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(ProfileToggleStyle())
                .disabled(!isAvailable || isHealthBusy)

                if isHealthBusy {
                    ProfileStatusLine(kind: .loading, text: "Запрашиваем доступ к\u{00A0}Apple\u{00A0}Health…")
                } else if let healthResult {
                    ProfileStatusLine(kind: healthResult.kind, text: healthMessage(for: healthResult))
                }
            }
            .gymCard()
            ProfileCaption(
                !isAvailable
                    ? "Apple\u{00A0}Health недоступен на этом устройстве"
                    : isOn && !isHealthBusy && !health.canSaveWorkouts
                        ? "Вес и рост подтягиваются, но сохранять тренировки запрещено. Разреши в\u{00A0}приложении «Здоровье»: фото профиля → Приложения → GYM."
                        : "Вес и рост подтягиваются из Apple\u{00A0}Health, а завершённые тренировки сохраняются в него."
            )
        }
    }

    private func healthMessage(for result: ProfileHealthResult) -> String {
        switch result {
        case .received:
            return result.message
        case .denied:
            return "\(result.message). Разреши его в\u{00A0}приложении «Здоровье»: фото профиля → Приложения → GYM."
        }
    }

    private func setHealthSync(_ isOn: Bool) {
        guard !isHealthBusy else { return }
        focus = nil
        Haptics.light()
        guard isOn else {
            healthResult = nil
            store.updateProfile { $0.healthSyncEnabled = false }
            return
        }
        healthResult = nil
        withAnimation(.easeInOut(duration: 0.2)) { pendingHealthSync = true }
        Task { @MainActor in
            let granted = await health.requestAccess()
            let snapshot = granted ? await health.readBody() : .init()
            // iOS says "handled" even when everything was declined: nothing to read and nothing to write is a refusal.
            guard granted, health.canSaveWorkouts || !snapshot.isEmpty else {
                Haptics.warning()
                withAnimation(.easeInOut(duration: 0.2)) {
                    // Reverts the switch: the stored value was never changed.
                    pendingHealthSync = nil
                    healthResult = .denied
                }
                return
            }
            store.updateProfile { profile in
                profile.healthSyncEnabled = true
                // Switched on by hand: the user wants the values from Health, whatever was typed before.
                if let weight = snapshot.weight { profile.setWeight(weight.value, at: weight.date) }
                if let height = snapshot.height { profile.setHeight(height.value, at: height.date) }
            }
            Haptics.success()
            withAnimation(.easeInOut(duration: 0.2)) {
                pendingHealthSync = nil
                healthResult = ProfileHealthResult(snapshot: snapshot)
            }
        }
    }

    // MARK: - Data

    private func dataSection(_ profile: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Данные")
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    Text("Все данные хранятся только на этом iPhone.")
                        .font(.subheadline)
                        .foregroundStyle(theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Сбросить все данные") {
                    focus = nil
                    isResetDialogPresented = true
                }
                .buttonStyle(SecondaryButtonStyle(destructive: true))
                .confirmationDialog(
                    "Сбросить все данные?",
                    isPresented: $isResetDialogPresented,
                    titleVisibility: .visible
                ) {
                    Button("Сбросить всё", role: .destructive) { resetAllData() }
                    Button("Отмена", role: .cancel) {}
                } message: {
                    Text(resetMessage(profile))
                }
            }
            .gymCard()
        }
    }

    private func resetMessage(_ profile: UserProfile) -> String {
        var message = "Тренировки, история и профиль будут стёрты с этого iPhone. Вернуть их не получится."
        if store.activeSession != nil {
            message += " Текущая тренировка тоже не сохранится."
        }
        if profile.healthSyncEnabled && health.isAvailable {
            message += " Тренировки, уже сохранённые в\u{00A0}Apple\u{00A0}Health, останутся там."
        }
        return message
    }

    private func resetAllData() {
        Haptics.warning()
        router.closeSession()
        router.workoutsPath = []
        router.progressPath = []
        store.resetAllData()
    }

    // MARK: - Footer

    private var footer: some View {
        Text(versionText)
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard let version, !version.isEmpty else { return "GYM" }
        return "GYM · версия \(version)"
    }
}
