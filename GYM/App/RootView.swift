import SwiftUI

/// Chooses between onboarding and the main interface and applies the theme to the whole app.
struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(HealthService.self) private var health
    @Environment(\.scenePhase) private var scenePhase

    /// Gender picked on the onboarding screen before the profile exists — lets the theme preview live.
    @State private var onboardingGender: Gender?

    private var theme: Theme {
        Theme.forGender(store.profile?.gender ?? onboardingGender ?? .male)
    }

    var body: some View {
        Group {
            if store.isOnboarded {
                MainTabView()
                    .transition(.opacity)
            } else {
                OnboardingView(previewGender: $onboardingGender)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: store.isOnboarded)
        .environment(\.theme, theme)
        .tint(theme.tint)
        .fontDesign(theme.fontDesign)
        .preferredColorScheme(theme.colorScheme)
        .onAppear {
            store.onSessionFinished = { [health, store] session in
                guard store.profile?.healthSyncEnabled == true else { return }
                Task { await health.saveWorkout(session) }
            }
            // A workout that was running when the app was closed opens right away.
            if store.isOnboarded, store.activeSession != nil {
                router.openSession()
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await refreshBodyMetricsFromHealth()
        }
    }

    /// With Health sync on, weight and height follow Apple Health.
    private func refreshBodyMetricsFromHealth() async {
        guard store.profile?.healthSyncEnabled == true else { return }
        let body = await health.readBody()
        store.updateProfile { profile in
            if let weight = body.weightKg { profile.weightKg = weight }
            if let height = body.heightCm { profile.heightCm = height }
        }
    }
}
