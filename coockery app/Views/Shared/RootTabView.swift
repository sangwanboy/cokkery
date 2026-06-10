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

    /// Set by WP6's 3-tier recovery when Tier 2 (backup + recreate) fires. Shown once as a
    /// dismissible banner, then cleared from UserDefaults so it doesn't re-appear.
    @State private var showDataResetBanner: Bool = false

    var body: some View {
        ZStack(alignment: .top) {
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

            if showDataResetBanner {
                dataResetBanner
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .animation(AppMotion.spring, value: showDataResetBanner)
        .onAppear {
            if UserDefaults.standard.bool(forKey: "ckDataResetOccurred") {
                showDataResetBanner = true
                UserDefaults.standard.removeObject(forKey: "ckDataResetOccurred")
            }
        }
    }

    /// One-time dismissible banner shown when a data migration failed and the store was
    /// recreated. Lets the user know without crashing or silently losing data context.
    private var dataResetBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColor.warningOnTint)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your recipe history was reset")
                    .font(AppFont.text(13, weight: .semibold))
                    .foregroundStyle(AppColor.warningOnTint)
                Text("A data error occurred. Your recipes are backed up in Files.")
                    .font(AppFont.text(11, weight: .regular))
                    .foregroundStyle(AppColor.warningOnTint.opacity(0.85))
            }
            Spacer(minLength: 0)
            Button {
                showDataResetBanner = false
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(AppColor.warningOnTint.opacity(0.7))
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.vertical, 10)
        .background(AppColor.warningTint)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous))
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 56) // below status bar
        .accessibilityElement(children: .combine)
    }
}
