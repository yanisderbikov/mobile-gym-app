import SwiftUI

@main
struct GYMApp: App {
    private let sync: PhoneSync
    @State private var store: AppStore
    @State private var router = AppRouter()
    @State private var health = HealthService()

    init() {
        ThemeAppearance.install()
        let store = AppStore(persistence: FilePersistence.standard())
        #if DEBUG
        DebugLaunch.apply(to: store)
        #endif
        sync = PhoneSync(store: store)
        _store = State(initialValue: store)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in sync.schedule() }
                .onOpenURL { url in
                    guard url.scheme == "gym-workout", url.host == "session" else { return }
                    if store.activeSession != nil {
                        router.openSession()
                    } else {
                        router.selectedTab = .workouts
                        router.workoutsPath = []
                    }
                }
                .onChange(of: store.activeSession?.id) { _, id in if id != nil { router.openSession() } }
                .environment(store)
                .environment(router)
                .environment(health)
                .environment(\.locale, Locale(identifier: "ru_RU"))
        }
    }
}

#if DEBUG
/// Launch arguments for development and screenshots (never active in release builds):
/// `-gymReset` wipes all data, `-gymDemo male|female` loads demo data and skips onboarding,
/// `-gymDemoSession` additionally starts a workout.
enum DebugLaunch {
    static func apply(to store: AppStore) {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-gymReset") {
            store.resetAllData()
        }
        if let index = arguments.firstIndex(of: "-gymDemo") {
            let gender: Gender = arguments.dropFirst(index + 1).first == "female" ? .female : .male
            store.resetAllData()
            DemoData.load(into: store, gender: gender, startSession: arguments.contains("-gymDemoSession"))
        }
    }
}
#endif
