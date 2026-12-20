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
            // A workout that was running when the app was closed opens right away.
            if store.isOnboarded, store.activeSession != nil {
                router.openSession()
            }
        }
        .saveFailureAlert(isOnTop: !router.isSessionPresented)
        .onChange(of: scenePhase) { store.retrySaving() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await refreshBodyMetricsFromHealth()
        }
    }

    /// With Health sync on, weight and height follow new measurements in Apple Health.
    private func refreshBodyMetricsFromHealth() async {
        guard store.profile?.healthSyncEnabled == true else { return }
        let body = await health.readBody()
        store.updateProfile { $0.takeMeasured(weight: body.weight, height: body.height) }
    }
}
