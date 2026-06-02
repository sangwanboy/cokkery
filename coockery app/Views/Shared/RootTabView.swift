import SwiftUI

// `AppTab` is defined canonically in `CokkeryTabBar.swift`.

/// Root container — uses Apple's iOS 26 `TabView` with the new `Tab` initializer.
/// On iOS 26 this renders the system's Liquid Glass tab bar automatically: floating capsule
/// chrome, native morphing selector, scroll-minimize behavior, the works. No custom bar code.
///
/// Selector tint follows the app's `.tint(AppColor.accent)` set in `coockery_appApp.swift`.
struct RootTabView: View {
    @State private var selection: AppTab = .home
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView()
            }
            Tab("Favorites", systemImage: "heart", value: .saved) {
                SavedRecipesView()
            }
            Tab("History", systemImage: "clock.arrow.circlepath", value: .history) {
                HistoryView()
            }
            Tab("Profile", systemImage: "person.crop.circle", value: .profile) {
                ProfileView()
            }
        }
    }
}
