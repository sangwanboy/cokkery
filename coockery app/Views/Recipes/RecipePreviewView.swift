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
    /// Optional callback to persist the chosen scalingFactor to the @Model Recipe.
    /// For B1 this is display-only; the hook is in place for future wiring.
    var onScaleChanged: ((Double) -> Void)? = nil
    /// Active (non-depleted) pantry items — used to compute truly missing ingredients
    /// and seed the shopping list. Pass from any call site that has a @Query on PantryItem.
    var activePantryItems: [PantryItem] = []

    @State private var scaleFactor: Double = 1.0
    @State private var addedToList: Bool = false
    @State private var showPrivacyExplainer = false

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
            if recipe.epicureGrounded {
                OnDeviceBadge()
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
    /// Tapping opens PrivacyExplainerSheet.
    private var provenanceFooter: some View {
        Button {
            showPrivacyExplainer = true
        } label: {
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
        }
        .buttonStyle(.plain)
        .accessibilityLabel("About how Cokkery uses your data")
        .sheet(isPresented: $showPrivacyExplainer) {
            PrivacyExplainerSheet()
        }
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

            // Serving scaling stepper (B1) — display-only multiplication on ingredient quantities
            HStack(spacing: 12) {
                Text("Servings")
                    .font(AppFont.text(13, weight: .medium))
                    .foregroundStyle(AppColor.textMuted)
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        if scaleFactor > 0.5 {
                            scaleFactor = max(0.5, scaleFactor - 0.5)
                            onScaleChanged?(scaleFactor)
                        }
                    } label: {
                        Image(systemName: "minus.circle")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(scaleFactor <= 0.5 ? AppColor.textMuted : AppColor.accent)
                    }
                    .disabled(scaleFactor <= 0.5)
                    .accessibilityLabel("Decrease servings")

                    Text(scaleFactor == 1.0 ? "×1" : scaleFactor.truncatingRemainder(dividingBy: 1) == 0 ? "×\(Int(scaleFactor))" : "×\(String(format: "%.1f", scaleFactor))")
                        .font(AppFont.text(14, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .frame(minWidth: 32)

                    Button {
                        scaleFactor = min(4.0, scaleFactor + 0.5)
                        onScaleChanged?(scaleFactor)
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(scaleFactor >= 4.0 ? AppColor.textMuted : AppColor.accent)
                    }
                    .disabled(scaleFactor >= 4.0)
                    .accessibilityLabel("Increase servings")
                }
            }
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
                    let display = scaleIngredient(name, by: scaleFactor)
                    ingredientChip(display, matched: recipe.matchedIngredients.contains(name))
                }
            }
        }
    }

    /// Scales a quantity prefix in an ingredient string by `factor`.
    /// Input examples: "2 cups pasta", "1/2 tsp salt", "pasta".
    /// If no numeric token is found, returns the string unchanged.
    private func scaleIngredient(_ raw: String, by factor: Double) -> String {
        guard factor != 1.0 else { return raw }
        // Match a leading integer or simple fraction (e.g. "1/2")
        let pattern = #"^(\d+(?:/\d+)?(?:\.\d+)?)\s+"#
        guard let rx = try? NSRegularExpression(pattern: pattern),
              let match = rx.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let range = Range(match.range(at: 1), in: raw) else { return raw }
        let numStr = String(raw[range])
        let value: Double
        if numStr.contains("/") {
            let parts = numStr.split(separator: "/").compactMap { Double($0) }
            guard parts.count == 2, parts[1] != 0 else { return raw }
            value = parts[0] / parts[1]
        } else {
            guard let v = Double(numStr) else { return raw }
            value = v
        }
        let scaled = value * factor
        let scaledStr = scaled.truncatingRemainder(dividingBy: 1) == 0
            ? "\(Int(scaled))"
            : String(format: "%.1f", scaled)
        return raw.replacingCharacters(in: range, with: scaledStr)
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
                .foregroundStyle(AppColor.textOnAccent)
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
            if !trulyMissingIngredients.isEmpty {
                Button {
                    let entries = trulyMissingIngredients.map {
                        ShoppingEntry(
                            name: $0.prefix(1).uppercased() + $0.dropFirst(),
                            source: .recipe,
                            sourceRecipeID: recipe.id
                        )
                    }
                    ShoppingStore.shared.addAll(entries)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    addedToList = true
                } label: {
                    Label(addedToList ? "Added to list" : "Add missing to list",
                          systemImage: addedToList ? "checkmark.circle.fill" : "cart.badge.plus")
                        .font(AppFont.text(14, weight: .medium))
                        .foregroundStyle(addedToList ? AppColor.textMuted : AppColor.accent)
                }
                .disabled(addedToList)
                .accessibilityLabel(addedToList
                    ? "Missing ingredients already added to shopping list"
                    : "Add \(trulyMissingIngredients.count) missing ingredients to shopping list")
                .padding(.horizontal, AppSpacing.edge)
                .padding(.top, 8)
            }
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

    /// Ingredients from this recipe that are not covered by the active pantry.
    /// Reuses RecipeDTO.isAlmostThereWith logic — does NOT duplicate the computation.
    private var trulyMissingIngredients: [String] {
        let activeNames = Set(activePantryItems.map { $0.name.lowercased() })
        return recipe.missingIngredients.filter { ingredient in
            let lower = ingredient.lowercased()
            return !activeNames.contains(where: { active in
                lower.contains(active) || active.contains(lower)
            })
        }
    }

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
