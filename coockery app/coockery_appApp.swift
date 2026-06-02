//
//  coockery_appApp.swift
//  coockery app
//

import SwiftUI
import SwiftData

@main
struct coockery_appApp: App {
    @State private var env = AppEnvironment()
    @State private var showSplash = true
    /// Observed so the view auto-switches from onboarding → RootTabView the moment the user
    /// taps "Get started" (which flips `hasOnboarded`).
    @State private var prefs = EquipmentPreferences.shared

    init() {
        registerCustomFonts()
        ConnectivityMonitor.shared.start()
        // Sweep any Live Activity orphans left over from a prior app launch
        // (app was killed mid-cooking, etc.). Without this, the user sees stacked
        // Lock-Screen cards as new cooking sessions create new activities on top
        // of the old ones the system was still keeping alive.
        Task { @MainActor in
            LiveActivityService.shared.dismissOrphanActivities()
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if prefs.hasOnboarded {
                    RootTabView()
                        .environment(env)
                        .modelContainer(AppEnvironment.modelContainer)
                        .tint(AppColor.accent)
                        .preferredColorScheme(nil)
                        .transition(.opacity)
                } else {
                    OnboardingView()
                        .tint(AppColor.accent)
                        .preferredColorScheme(nil)
                        .transition(.opacity)
                }

                if showSplash {
                    SplashView { withAnimation(.easeOut(duration: 0.35)) { showSplash = false } }
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: prefs.hasOnboarded)
        }
    }

    private func registerCustomFonts() {
        #if DEBUG
        let expected = [
            "Fraunces72pt-Regular", "Fraunces72pt-SemiBold", "Fraunces72pt-Bold",
            "Inter-Regular", "Inter-Medium", "Inter-SemiBold", "Inter-Bold"
        ]
        let registered = UIFont.familyNames.flatMap { UIFont.fontNames(forFamilyName: $0) }
        let missing = expected.filter { !registered.contains($0) }
        if !missing.isEmpty {
            print("⚠️ Missing fonts at runtime: \(missing)")
        }
        #endif
    }
}
