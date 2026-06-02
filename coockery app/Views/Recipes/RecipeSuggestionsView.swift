// TODO: remove after the chat-based recipe-discovery flow stabilizes (RecipeChatView).
// Kept for one release as a fallback in case we need to revert.
import SwiftUI
import SwiftData

struct RecipeSuggestionsView: View {
    let displays: [RecipeDisplay]
    let detectedIngredients: [IngredientDTO]
    let onDismiss: () -> Void
    let onSelect: (RecipeDisplay) -> Void
    /// Called when the user taps "Retry photo" on a failed card. The parent re-runs the
    /// hero-image generation for just that recipe.
    var onRetryImage: (RecipeDisplay) -> Void = { _ in }

    @Environment(\.modelContext) private var context
    @Query private var allRecipes: [Recipe]
    @State private var ingredientsExpanded = false
    /// Set by a long-press on any recipe card → triggers the full-screen preview cover.
    @State private var previewPayload: RecipePreviewPayload?
    /// The display whose preview is open — needed so "Start cooking" from the preview can
    /// route through `onSelect` with the right RecipeDisplay (carrying the live image).
    @State private var pendingDisplay: RecipeDisplay?

    private func isFavorite(_ id: UUID) -> Bool {
        allRecipes.first(where: { $0.id == id })?.isSaved == true
    }

    private func toggleFavorite(_ display: RecipeDisplay) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let id = display.recipe.id
        if let existing = allRecipes.first(where: { $0.id == id }) {
            existing.isSaved.toggle()
            if existing.heroImageData == nil { existing.heroImageData = display.imageData }
        } else {
            let model = Recipe(dto: display.recipe)
            model.isSaved = true
            model.heroImageData = display.imageData
            context.insert(model)
        }
        try? context.save()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                topControlRow
                header
                ingredientChips
                cardsList
            }
            .padding(.top, 50) // status bar
        }
        .background(AppColor.background.ignoresSafeArea())
        .fullScreenCover(item: $previewPayload) { payload in
            RecipePreviewView(
                recipe: payload.recipe,
                imageData: payload.imageData,
                gradient: payload.gradient,
                isFavorite: isFavorite(payload.recipe.id),
                onBack: {
                    previewPayload = nil
                    pendingDisplay = nil
                },
                onToggleFavorite: {
                    if let d = pendingDisplay { toggleFavorite(d) }
                },
                onStartCooking: {
                    if let d = pendingDisplay {
                        previewPayload = nil
                        pendingDisplay = nil
                        // Defer so the preview cover finishes dismissing before the parent
                        // opens the cooking cover — iOS allows only one fullScreenCover at
                        // a time and stacking two changes in the same runloop tick produces
                        // a visible flicker / dropped animation.
                        DispatchQueue.main.async {
                            onSelect(d)
                        }
                    }
                }
            )
        }
    }

    private var topControlRow: some View {
        HStack {
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel("Close")
            Spacer()
            Text("\(detectedIngredients.count) ingredients found")
                .font(AppFont.text(13, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Here's what you can make")
                .font(AppFont.title1)
                .foregroundStyle(AppColor.textPrimary)
                .kerning(-0.6)
                .lineSpacing(2)
            Text("Pull down to get different ideas")
                .font(AppFont.text(14, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 12)
    }

    /// Horizontal-scrolling row of ingredient pills + a tap-to-expand to see all.
    @ViewBuilder
    private var ingredientChips: some View {
        if !detectedIngredients.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("I found")
                        .font(AppFont.text(12, weight: .semibold))
                        .textCase(.uppercase)
                        .kerning(0.6)
                        .foregroundStyle(AppColor.textMuted)
                    Spacer()
                    Button {
                        withAnimation(AppMotion.spring) { ingredientsExpanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(ingredientsExpanded ? "Hide" : "Show all")
                            Image(systemName: ingredientsExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .font(AppFont.text(12, weight: .semibold))
                        .foregroundStyle(AppColor.accent)
                    }
                }
                if ingredientsExpanded {
                    // Wrapped grid of every detected ingredient
                    FlowLayout(spacing: 6) {
                        ForEach(detectedIngredients) { ing in
                            Pill(title: ing.name)
                        }
                    }
                } else {
                    // Horizontal scroll of the top ingredients
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(detectedIngredients.prefix(8)) { ing in
                                Pill(title: ing.name)
                            }
                            if detectedIngredients.count > 8 {
                                Text("+\(detectedIngredients.count - 8)")
                                    .font(AppFont.text(13, weight: .semibold))
                                    .foregroundStyle(AppColor.textMuted)
                                    .padding(.horizontal, 6)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, AppSpacing.edge)
            .padding(.top, 14)
        }
    }

    private var cardsList: some View {
        VStack(spacing: 12) {
            ForEach(Array(displays.enumerated()), id: \.element.id) { (idx, display) in
                RecipeCard(
                    display: display,
                    gradient: RecipeGradient.forIndex(idx),
                    isBestMatch: idx == 0,
                    isFavorite: isFavorite(display.recipe.id),
                    // Tap (and long-press) both open the full-screen preview so the user
                    // can see what they're about to cook. Cooking starts only when they
                    // tap "Start cooking" on the preview.
                    onTap: {
                        pendingDisplay = display
                        previewPayload = RecipePreviewPayload(
                            recipe: display.recipe,
                            imageData: display.imageData,
                            gradient: RecipeGradient.forIndex(idx)
                        )
                    },
                    onToggleFavorite: { toggleFavorite(display) },
                    onRetryImage: { onRetryImage(display) }
                )
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.4)
                        .onEnded { _ in
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            pendingDisplay = display
                            previewPayload = RecipePreviewPayload(
                                recipe: display.recipe,
                                imageData: display.imageData,
                                gradient: RecipeGradient.forIndex(idx)
                            )
                        }
                )
            }
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 16)
        .padding(.bottom, 120) // tab bar clearance
    }
}

/// Minimal flow layout (wraps children left-to-right onto multiple rows) for the
/// "show all ingredients" expanded view. Uses SwiftUI's `Layout` protocol.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if rowWidth + size.width > width {
                totalHeight += rowHeight + spacing
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: totalHeight + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        var x: CGFloat = bounds.minX
        var y: CGFloat = bounds.minY
        var rowHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > bounds.minX + width {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            s.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

#Preview {
    RecipeSuggestionsView(
        displays: MockRecipes.sample.map { RecipeDisplay(recipe: $0) },
        detectedIngredients: MockRecipes.detectedIngredients,
        onDismiss: {},
        onSelect: { _ in }
    )
    .modelContainer(for: [Recipe.self, CookingStep.self, CookingSession.self, Ingredient.self, ChatMessage.self], inMemory: true)
}
