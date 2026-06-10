import SwiftUI

/// Full-screen recipe preview shown on long-press from any recipe surface in the app.
/// Top: back button. Body: hero image + summary + ingredients + scrollable steps.
/// Bottom: "Start cooking" primary button — fires `onStartCooking`, parent typically
/// dismisses the preview AND opens `CookingModeView` for this recipe.
struct RecipePreviewView: View {
    let recipe: RecipeDTO
    var imageData: Data? = nil
    var gradient: [Color] = RecipeGradient.terracotta
    var isFavorite: Bool = false
    var onBack: () -> Void = {}
    var onToggleFavorite: () -> Void = {}
    var onStartCooking: () -> Void = {}

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AppColor.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            hero
                                .frame(width: geo.size.width, height: 280)
                                .clipped()
                            VStack(alignment: .leading, spacing: 20) {
                                titleBlock
                                trustRow
                                if !recipe.summary.isEmpty {
                                    Text(recipe.summary)
                                        .font(AppFont.text(15, weight: .regular))
                                        .foregroundStyle(AppColor.textMuted)
                                        .lineLimit(4)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                if !allIngredients.isEmpty {
                                    ingredientsBlock
                                }
                                if !sortedSteps.isEmpty {
                                    stepsBlock
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, AppSpacing.edge)
                            .padding(.top, 20)
                            .padding(.bottom, 24)
                        }
                        .frame(width: geo.size.width)
                    }
                    bottomBar
                }
                .frame(width: geo.size.width)

                // Floating top bar (back + favorite) overlaid above the hero.
                VStack {
                    topBar
                    Spacer()
                }
                .frame(width: geo.size.width)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: - Components

    /// Visible trust signals — turns the app's *invisible* correctness work (equipment-aware
    /// generation, photo doneness checks) into something the user can see, which is the
    /// research-backed differentiator vs. generic "AI slop" recipe apps.
    private var trustRow: some View {
        FlowLayout(spacing: 8) {
            trustPill(icon: "checkmark.seal.fill", text: "Made for your kitchen")
            if hasDonenessCheck {
                trustPill(icon: "camera.viewfinder", text: "Doneness check")
            }
        }
    }

    private func trustPill(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
            Text(text)
                .font(AppFont.text(12, weight: .semibold))
        }
        .foregroundStyle(AppColor.accent)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(AppColor.accent.opacity(0.14)), in: Capsule())
        .accessibilityElement(children: .combine)
    }

    /// Honest provenance line — both a trust signal and a food-safety nudge. Sourced directly
    /// from the deep-research finding that grounding + visible human-judgment cues are what
    /// separate a trustworthy AI cooking app from the "dangerous AI recipe" narrative.
    private var provenanceFooter: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
            Text("AI-suggested and tuned to your kitchen. Trust your senses on doneness and food safety.")
                .font(AppFont.text(12, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var topBar: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel("Back")

            Spacer()

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isFavorite ? AppColor.accent : AppColor.textPrimary)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 50)
    }

    @ViewBuilder
    private var hero: some View {
        if let data = imageData, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(recipe.name)
                .font(AppFont.display(26, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)
                .kerning(-0.5)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Text("\(recipe.totalMinutes) min")
                Text("·")
                Text(recipe.difficulty.label)
                if !recipe.matchedIngredients.isEmpty || !recipe.missingIngredients.isEmpty {
                    Text("·")
                    Text("\(recipe.matchedIngredients.count)/\(recipe.matchedIngredients.count + recipe.missingIngredients.count) matched")
                }
            }
            .font(AppFont.text(13, weight: .medium))
            .foregroundStyle(AppColor.textMuted)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var ingredientsBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ingredients")
                .font(AppFont.text(11, weight: .bold))
                .textCase(.uppercase)
                .kerning(0.8)
                .foregroundStyle(AppColor.textMuted)
            FlowLayout(spacing: 6) {
                ForEach(allIngredients, id: \.self) { name in
                    ingredientChip(name, matched: recipe.matchedIngredients.contains(name))
                }
            }
        }
    }

    private func ingredientChip(_ name: String, matched: Bool) -> some View {
        Text(name)
            .font(AppFont.text(13, weight: .semibold))
            .foregroundStyle(matched ? AppColor.accent : AppColor.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassEffect(
                .regular.tint(matched ? AppColor.accent.opacity(0.16) : AppColor.background.opacity(0.5)),
                in: Capsule()
            )
    }

    private var stepsBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Steps")
                    .font(AppFont.text(11, weight: .bold))
                    .textCase(.uppercase)
                    .kerning(0.8)
                    .foregroundStyle(AppColor.textMuted)
                Spacer()
                Text("\(sortedSteps.count) total")
                    .font(AppFont.text(11, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(sortedSteps, id: \.order) { step in
                    stepRow(step)
                }
            }
        }
    }

    private func stepRow(_ step: CookingStepDTO) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(step.order)")
                .font(AppFont.text(13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(AppColor.accent))
            VStack(alignment: .leading, spacing: 3) {
                if let label = step.label, !label.isEmpty {
                    Text(label)
                        .font(AppFont.text(14, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text(step.instruction)
                    .font(AppFont.text(13, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if step.timerSeconds > 0 {
                    Text(TimerService.format(TimeInterval(step.timerSeconds)))
                        .font(AppFont.text(11, weight: .semibold))
                        .foregroundStyle(AppColor.accent)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(AppColor.hairline).frame(height: 0.5)
            provenanceFooter
                .padding(.horizontal, AppSpacing.edge)
                .padding(.top, 12)
            PrimaryButton(
                "Start cooking",
                trailingText: "→",
                action: onStartCooking
            )
            .padding(.horizontal, AppSpacing.edge)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(AppColor.background.ignoresSafeArea())
    }

    // MARK: - Helpers

    private var sortedSteps: [CookingStepDTO] {
        recipe.steps.sorted(by: { $0.order < $1.order })
    }

    /// Whether any step has a photo-based doneness check — surfaced as a trust pill so the
    /// user knows the app will help them verify the result, not just hand over instructions.
    private var hasDonenessCheck: Bool {
        recipe.steps.contains { $0.requiresPhotoCheck }
    }

    private var allIngredients: [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for name in recipe.matchedIngredients + recipe.missingIngredients {
            let key = name.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                ordered.append(name)
            }
        }
        return ordered
    }
}

/// Payload struct used with `.fullScreenCover(item:)` to present `RecipePreviewView` from
/// any recipe surface. Made Identifiable via a stable id (the recipe's UUID) so SwiftUI
/// can drive the cover lifecycle.
struct RecipePreviewPayload: Identifiable, Hashable {
    let id: UUID
    let recipe: RecipeDTO
    let imageData: Data?
    let gradient: [Color]

    init(recipe: RecipeDTO, imageData: Data?, gradient: [Color]) {
        self.id = recipe.id
        self.recipe = recipe
        self.imageData = imageData
        self.gradient = gradient
    }

    static func == (lhs: RecipePreviewPayload, rhs: RecipePreviewPayload) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

#Preview {
    RecipePreviewView(
        recipe: MockRecipes.lemonGarlicPasta,
        imageData: nil,
        gradient: RecipeGradient.terracotta,
        onBack: {},
        onStartCooking: {}
    )
}
