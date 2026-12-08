//  VirtuveApp.swift — entry point. Live Supabase by default; `-demo <scenario>` (UI tests,
//  screenshots) swaps in the in-memory DemoBackend and pins the clock to 18:30 today.
//  Other launch args: `-uitest` (fast AI, no animations wait), `-open <url>` (route after
//  launch, e.g. virtuve://tab/kitchen), `-onboarded YES|NO`.

import SwiftUI
import UserNotifications

@main
struct VirtuveApp: App {
    @State private var model: AppModel
    @State private var router = AppRouter()

    init() {
        let args = ProcessInfo.processInfo.arguments
        let defaults = UserDefaults.standard
        if let i = args.firstIndex(of: "-demo") {
            let name = i + 1 < args.count ? args[i + 1] : "default"
            let scenario = DemoScenario(rawValue: name) ?? .default
            // Pin "now" to 18:30 today so greetings and dates are stable.
            let pinned = Day.calendar.date(bySettingHour: 18, minute: 30, second: 0, of: Date()) ?? Date()
            Day.now = { pinned }
            let fast = args.contains("-uitest")
            defaults.set(scenario != .onboarding, forKey: "virtuve.onboarded")
            if scenario == .onboarding || scenario == .nohouse { defaults.removeObject(forKey: "virtuve.activeHousehold") }
            _model = State(initialValue: AppModel(backend: DemoBackend(scenario: scenario, delay: fast ? 0.35 : 1.2), isDemo: true))
        } else {
            _model = State(initialValue: AppModel(backend: LiveBackend()))
        }
        if args.contains("-uitest") { UIView.setAnimationsEnabled(true) }
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(router)
        }
    }
}
