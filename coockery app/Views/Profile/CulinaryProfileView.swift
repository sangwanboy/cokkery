import SwiftUI

struct CulinaryProfileView: View {
    let profile: CulinaryProfile

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                Text("Your culinary profile")
                    .font(AppFont.largeTitle)
                    .foregroundStyle(AppColor.textPrimary)
                    .kerning(-0.8)
                    .padding(.top, 12)

                tasteSection
                kitchenSection
                cookingSection
                onDeviceFootnote
                Spacer()
            }
            .padding(.horizontal, AppSpacing.edge)
            .padding(.top, 44)
            .padding(.bottom, 120)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Taste section

    @ViewBuilder
    private var tasteSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Taste").micro()

            if let taste = profile.tasteSection {
                if !taste.topCuisines.isEmpty {
                    cuisineChipsView(affinities: taste.topCuisines)
                }
                if let flavor = taste.dominantFlavorLean {
                    flavorRow(flavor: flavor)
                }
                timePreferenceRow(pref: taste.timePreference)
                Text("\(taste.ratedCookCount) rated cook\(taste.ratedCookCount == 1 ? "" : "s") contributing to this profile")
                    .font(AppFont.footnote)
                    .foregroundStyle(AppColor.textMuted)
            } else {
                // Below-gate state
                let ratedCount = belowGateRatedCount
                let needed = max(TasteProfileService.minimumRatedCooks - ratedCount, 0)
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text("Rate \(needed) more cook\(needed == 1 ? "" : "s") to unlock your taste profile")
                        .font(AppFont.text(15, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    ProgressView(value: Double(ratedCount),
                                 total: Double(TasteProfileService.minimumRatedCooks))
                        .tint(AppColor.accent)
                        .accessibilityLabel("Progress: \(ratedCount) of \(TasteProfileService.minimumRatedCooks) rated cooks")
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private var belowGateRatedCount: Int {
        // Use the accurate ratedCookCount from CookingSection (complete + rated sessions)
        profile.cookingSection.ratedCookCount
    }

    private func cuisineChipsView(affinities: [CulinaryProfile.TasteSection.CuisineAffinity]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Cuisine affinities")
                .font(AppFont.text(13, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
            FlowLayout(spacing: 8) {
                ForEach(affinities, id: \.label) { affinity in
                    cuisineChip(affinity: affinity)
                }
            }
        }
    }

    private func cuisineChip(affinity: CulinaryProfile.TasteSection.CuisineAffinity) -> some View {
        HStack(spacing: 0) {
            Text(affinity.label)
                .font(AppFont.pillLabel)
                .foregroundStyle(AppColor.textPrimary)
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .padding(.vertical, 8)
            // Subtle weight bar: a thin terracotta strip whose width scales with normalizedWeight
            GeometryReader { geo in
                Rectangle()
                    .fill(AppColor.accent.opacity(0.5 + 0.5 * affinity.normalizedWeight))
                    .frame(width: max(3, geo.size.width * affinity.normalizedWeight))
                    .frame(maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
            }
            .frame(width: 24)
            .padding(.trailing, 8)
        }
        .background(
            Capsule(style: .continuous).fill(AppColor.backgroundElevated)
        )
        .overlay(
            Capsule(style: .continuous).strokeBorder(AppColor.hairline, lineWidth: 1)
        )
        .frame(height: 36)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(affinity.label), affinity \(Int(affinity.normalizedWeight * 100))%")
    }

    private func flavorRow(flavor: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "fork.knife")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppColor.accent)
                .frame(width: 20)
            Text("Flavor lean: \(flavor)")
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textBody)
        }
        .accessibilityLabel("Flavor lean: \(flavor)")
    }

    private func timePreferenceRow(pref: CulinaryProfile.TasteSection.TimePreference) -> some View {
        let (icon, text): (String, String) = {
            switch pref {
            case .quick:     return ("hare",     "Prefers quick weeknight meals")
            case .leisurely: return ("tortoise",  "Enjoys longer, more involved cooks")
            case .neutral:   return ("clock",     "No strong time preference yet")
            }
        }()
        return HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppColor.accent)
                .frame(width: 20)
            Text(text)
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textBody)
        }
        .accessibilityLabel(text)
    }

    // MARK: - Kitchen section

    private var kitchenSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Kitchen").micro()

            // Equipment pills
            if !profile.kitchenSection.equipment.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text("Equipment")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                    FlowLayout(spacing: 8) {
                        ForEach(profile.kitchenSection.equipment, id: \.self) { eq in
                            Pill(title: eq, isActive: false)
                                .accessibilityLabel(eq)
                        }
                    }
                }
            }

            // Pantry stats
            pantryStatRow("Pantry items", "\(profile.kitchenSection.totalActiveItems) active")
            pantryStatRow("Staples", "\(profile.kitchenSection.stapleCount)")
            pantryStatRow("Perishables", "\(profile.kitchenSection.perishableCount)")
            if profile.kitchenSection.restockPendingCount > 0 {
                pantryStatRow("Restock pending",
                              "\(profile.kitchenSection.restockPendingCount)",
                              accent: true)
            }

            // Oldest perishables
            if !profile.kitchenSection.oldestPerishables.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("Use soon")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                    ForEach(profile.kitchenSection.oldestPerishables, id: \.name) { item in
                        oldestPerishableRow(item: item)
                    }
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private func pantryStatRow(_ label: String, _ value: String, accent: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(AppFont.text(15, weight: .medium))
                .foregroundStyle(AppColor.textMuted)
            Spacer()
            Text(value)
                .font(AppFont.text(15, weight: .semibold))
                .foregroundStyle(accent ? AppColor.warning : AppColor.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }

    private func oldestPerishableRow(item: CulinaryProfile.KitchenSection.OldestPerishable) -> some View {
        HStack {
            Text(item.name)
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textBody)
            Spacer()
            if let label = item.agingLabel {
                Text(label)
                    .font(AppFont.caption1)
                    .foregroundStyle(item.agingLabel == "Use now" ? AppColor.error : AppColor.warning)
            } else if let days = item.daysUntilExpiry {
                Text("\(days)d left")
                    .font(AppFont.caption1)
                    .foregroundStyle(AppColor.textMuted)
            } else {
                Text("Unknown expiry")
                    .font(AppFont.caption1)
                    .foregroundStyle(AppColor.textMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name)\(item.agingLabel.map { ", \($0)" } ?? "")")
    }

    // MARK: - Cooking section

    private var cookingSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Cooking stats").micro()

            cookStatRow("Total cooks",     "\(profile.cookingSection.totalCooks)")
            cookStatRow("Completed",       "\(profile.cookingSection.completedCooks)")
            cookStatRow("Abandoned",       "\(profile.cookingSection.abandonedCooks)")
            cookStatRow("Cooks this week", "\(profile.cookingSection.cooksInLast7Days)")

            if !profile.cookingSection.topRatedDishNames.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("Top-rated dishes")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                    ForEach(profile.cookingSection.topRatedDishNames, id: \.self) { name in
                        HStack(spacing: 8) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppColor.accent)
                            Text(name)
                                .font(AppFont.text(15, weight: .regular))
                                .foregroundStyle(AppColor.textBody)
                        }
                        .accessibilityLabel(name)
                    }
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private func cookStatRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(AppFont.text(15, weight: .medium))
                .foregroundStyle(AppColor.textMuted)
            Spacer()
            Text(value)
                .font(AppFont.text(15, weight: .semibold))
                .foregroundStyle(AppColor.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }

    // MARK: - On-device footnote

    private var onDeviceFootnote: some View {
        VStack(alignment: .center, spacing: AppSpacing.sm) {
            OnDeviceBadge()
            Text("Your taste profile and prose portrait are generated entirely on this device. Nothing about your cooking history is sent to any server.")
                .font(AppFont.footnote)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, AppSpacing.sm)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("On-device privacy footnote: your taste profile is generated on this device only")
    }
}
