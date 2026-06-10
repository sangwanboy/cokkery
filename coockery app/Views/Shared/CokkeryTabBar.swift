import SwiftUI

enum AppTab: String, CaseIterable, Hashable {
    case home, saved, pantry, profile
    // history is now a sub-view of ProfileView (see ProfileView.swift)

    var title: String {
        switch self {
        case .home:    return "Home"
        case .saved:   return "Favorites"
        case .pantry:  return "Pantry"
        case .profile: return "Profile"
        }
    }
    var systemImage: String {
        switch self {
        case .home:    return "house"
        case .saved:   return "heart"
        case .pantry:  return "refrigerator"
        case .profile: return "person.crop.circle"
        }
    }
    var systemImageFilled: String {
        switch self {
        case .home:    return "house.fill"
        case .saved:   return "heart.fill"
        case .pantry:  return "refrigerator"
        case .profile: return "person.crop.circle.fill"
        }
    }
}

/// Liquid Glass tab bar — iOS 26 only, following Apple's canonical morph pattern.
///
/// Pattern (per Apple's WWDC25 + `glassEffectID` docs):
///   - The outer pill chrome is its own `glassEffect()` background, OUTSIDE any container, so
///     it never morphs (always sharp).
///   - The selector lives inside `GlassEffectContainer`. There's a per-tab glass view guarded
///     by `if selection == tab`, each tagged with a *unique* `glassEffectID(tab, namespace)`
///     in a shared namespace. Only one ever exists at a time.
///   - When the user switches tabs, one ID's view disappears and another ID's view appears
///     within the same container. The container detects the swap and **morphs the glass shape
///     between the two positions** — the canonical "liquid leapfrog" Apple's system tab bar
///     does.
///   - All state changes happen inside `withAnimation(.spring(...))` so the morph is driven by
///     SwiftUI's animation system (not a `.animation` modifier).
///
/// Icons live on TOP of the glass container (outside it) — `GlassEffectContainer` renders
/// glass on a dedicated layer that floats above sibling content within it, which would hide
/// any icon placed inside.
struct CokkeryTabBar: View {
    @Binding var selection: AppTab

    private let tabs = AppTab.allCases
    private let barHeight: CGFloat = 60
    /// At rest the selector is INSET 4pt on every side from its tab cell — visibly smaller
    /// than the cell, sitting fully inside the bar's chrome.
    private let selectorRestInset: CGFloat = 4
    /// When the user is actively touching/holding a tab, the selector grows to 4pt OUTSIDE
    /// the cell on every side — sticking out of the bar in all directions. The transition
    /// from rest → pressed is what the user perceives as "enlarges on tap."
    private let selectorPressOverhang: CGFloat = 4

    @State private var isDragging = false
    @State private var isPressed = false
    @Namespace private var glassNamespace

    var body: some View {
        GeometryReader { geo in
            let tabWidth = geo.size.width / CGFloat(tabs.count)
            // Positive when pressed (selector grows beyond the tab cell), negative at rest
            // (selector inset inside the cell). The frame applies this on every side so the
            // change is uniform — the selector "pops out" of the bar on tap, then settles
            // back in when released.
            let selectorSizeDelta: CGFloat = isPressed ? selectorPressOverhang : -selectorRestInset

            ZStack {
                // Outer pill chrome — neutral glass, never morphs.
                Color.clear
                    .frame(width: geo.size.width, height: barHeight)
                    .glassEffect(.regular, in: Capsule())

                // Selector layer — per-tab glass surfaces inside a GlassEffectContainer.
                // Only the active tab renders a glass capsule; the container morphs the
                // glass shape from one tab's position to another when `selection` changes.
                // Selector is narrower than its cell horizontally (clearly contained) but
                // TALLER than the bar vertically, so it visibly enlarges out of the chrome
                // when it lands on a tab.
                GlassEffectContainer(spacing: 30) {
                    HStack(spacing: 0) {
                        ForEach(tabs, id: \.self) { tab in
                            ZStack {
                                if selection == tab {
                                    Capsule()
                                        .fill(Color.clear)
                                        .glassEffect(
                                            .regular.tint(AppColor.accent.opacity(0.18)),
                                            in: Capsule()
                                        )
                                        .glassEffectID(tab.rawValue, in: glassNamespace)
                                        .frame(
                                            width: tabWidth + selectorSizeDelta * 2,
                                            height: barHeight + selectorSizeDelta * 2
                                        )
                                }
                            }
                            .frame(width: tabWidth, height: barHeight)
                        }
                    }
                }
                .frame(width: geo.size.width, height: barHeight)

                // Icons — on TOP of the glass container, always visible.
                HStack(spacing: 0) {
                    ForEach(tabs, id: \.self) { tab in
                        Button {
                            // `.bouncy` is Apple's canonical iOS 26 spring for Liquid Glass
                            // transitions — moderate overshoot, smooth resolve. Same as what
                            // the system tab bar uses.
                            withAnimation(.bouncy) { selection = tab }
                        } label: {
                            Image(systemName: selection == tab ? tab.systemImageFilled : tab.systemImage)
                                .font(.system(size: 22, weight: selection == tab ? .semibold : .regular))
                                .foregroundStyle(selection == tab ? AppColor.accent : AppColor.textMuted)
                                .frame(width: tabWidth, height: barHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tab.title)
                        .accessibilityAddTraits(selection == tab ? [.isSelected, .isButton] : .isButton)
                    }
                }
            }
            .frame(width: geo.size.width, height: barHeight)
            .contentShape(Capsule())
            .simultaneousGesture(slideGesture(tabWidth: tabWidth))
            // Press detection — LongPressGesture flips isPressed on after ~80ms of touch,
            // DragGesture(0).onEnded reliably catches touch-up (LongPressGesture.onEnded
            // misses many cases when the touch moves).
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.08, maximumDistance: .infinity)
                    .onChanged { _ in
                        withAnimation(.bouncy) { isPressed = true }
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { _ in
                        withAnimation(.bouncy) { isPressed = false }
                    }
            )
        }
        .frame(height: barHeight)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    /// Live slide: as the finger moves across the bar, the selection updates per finger x.
    /// `minimumDistance: 6` lets quick taps fall through to the inner Button gestures.
    private func slideGesture(tabWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if !isDragging { isDragging = true }
                let clampedX = max(0, min(tabWidth * CGFloat(tabs.count) - 1, value.location.x))
                let idx = Int(clampedX / tabWidth)
                let newTab = tabs[idx]
                if newTab != selection {
                    withAnimation(.bouncy) { selection = newTab }
                }
            }
            .onEnded { _ in isDragging = false }
    }
}

#Preview {
    VStack {
        Spacer()
        CokkeryTabBar(selection: .constant(.home))
    }
    .background(AppColor.background)
}
