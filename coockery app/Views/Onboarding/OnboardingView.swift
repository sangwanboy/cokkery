import SwiftUI

/// First-launch flow. Shown once, before `RootTabView`, while `EquipmentPreferences.shared.hasOnboarded`
/// is false. After the user picks their appliances and taps Get Started, sets `hasOnboarded = true`
/// and dismisses (parent swaps in the main app).
///
/// The equipment selection drives recipe suggestions — the AI is told which appliances the user
/// has so it doesn't suggest "broil in the oven" to someone who only has a stovetop.
struct OnboardingView: View {
    @State private var prefs = EquipmentPreferences.shared

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 28) {
                        header
                        equipmentGrid
                    }
                    .padding(.horizontal, AppSpacing.edge)
                    .padding(.top, 64)
                    .padding(.bottom, 24)
                }
                continueBar
            }
        }
    }

    private var background: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            RadialGradient(
                colors: [AppColor.accent.opacity(0.18), AppColor.accent.opacity(0)],
                center: .top,
                startRadius: 0,
                endRadius: 240
            )
            .frame(width: 460, height: 460)
            .offset(y: -60)
            .allowsHitTesting(false)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Welcome to")
                .font(AppFont.text(15, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
                .textCase(.uppercase)
                .kerning(0.8)
            Text("Cookery")
                .font(AppFont.display(44, weight: .bold))
                .foregroundStyle(AppColor.accent)
                .kerning(-1)
            Text("Cook what's already in your fridge.")
                .font(AppFont.display(22, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)
                .padding(.top, 12)
            Text("Snap your ingredients and I'll turn them into dinner — less waste, no extra shopping. First, pick what you cook with so I only suggest recipes you can actually make. Change these anytime in Settings.")
                .font(AppFont.text(14, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var equipmentGrid: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(CookingEquipment.allCases) { equipment in
                EquipmentTile(
                    equipment: equipment,
                    isSelected: prefs.enabled.contains(equipment),
                    onTap: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(.init(duration: 0.32, bounce: 0.3))) {
                            prefs.toggle(equipment)
                        }
                    }
                )
            }
        }
    }

    private var continueBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(AppColor.hairline).frame(height: 0.5)
            PrimaryButton(
                prefs.enabled.isEmpty ? "Pick at least one to continue" : "Get started",
                trailingText: prefs.enabled.isEmpty ? nil : "→",
                isDisabled: prefs.enabled.isEmpty,
                action: {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    prefs.hasOnboarded = true
                }
            )
            .padding(.horizontal, AppSpacing.edge)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .background(AppColor.background.ignoresSafeArea())
    }
}

/// One tappable tile in the equipment grid — icon + label + selected ring.
private struct EquipmentTile: View {
    let equipment: CookingEquipment
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isSelected ? AppColor.accent : AppColor.backgroundElevated)
                        .frame(width: 56, height: 56)
                    Image(systemName: equipment.systemImage)
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(isSelected ? .white : AppColor.textPrimary)
                }
                Text(equipment.displayName)
                    .font(AppFont.text(14, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(AppColor.backgroundElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .strokeBorder(isSelected ? AppColor.accent : AppColor.hairline,
                                  lineWidth: isSelected ? 2 : 1)
            )
            .appShadow(.card)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(equipment.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}

#Preview {
    OnboardingView()
}
