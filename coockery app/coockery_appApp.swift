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
        #if DEBUG
        // UI-test hook: skip onboarding so tests land directly on the Home tab.
        if ProcessInfo.processInfo.arguments.contains("-CKDebugSkipOnboarding") {
            EquipmentPreferences.shared.hasOnboarded = true
        }
        #endif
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
            .onOpenURL { url in
                guard url.scheme == "cokkery",
                      url.host == "cooking" else { return }
                Task { @MainActor in
                    CookingActivityCoordinator.shared.requestCookingDeepLink()
                }
            }
        }
    }

    private func registerCustomFonts() {
        #if DEBUG
        let missing = FontAudit.missingFonts()
        assert(missing.isEmpty, "Missing custom fonts at runtime: \(missing) — check UIAppFonts filenames vs PostScript names")
        #endif
    }
}

// MARK: - Font audit (WP2)
// FontAudit is internal so @testable import coockery_app reaches it from tests.
enum FontAudit {
    static let expectedPostScriptNames = [
        "Fraunces72pt-Regular", "Fraunces72pt-SemiBold", "Fraunces72pt-Bold",
        "Inter-Regular", "Inter-Medium", "Inter-SemiBold", "Inter-Bold"
    ]
    static func missingFonts() -> [String] {
        let registered = Set(UIFont.familyNames.flatMap { UIFont.fontNames(forFamilyName: $0) })
        return expectedPostScriptNames.filter { !registered.contains($0) }
    }
}
