import SwiftUI
import SwiftData

struct SavedRecipesView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppEnvironment.self) private var env
    @Query(filter: #Predicate<Recipe> { $0.isSaved == true }, sort: \Recipe.createdAt, order: .reverse)
    private var saved: [Recipe]
    /// All sessions — used to look up best rating for each saved recipe (B1).
    @Query private var allSessions: [CookingSession]
    /// Active pantry items — passed to RecipePreviewView to compute truly missing ingredients (D1).
    @Query(filter: #Predicate<PantryItem> { !$0.isDepleted }, sort: \PantryItem.addedAt, order: .forward)
    private var activePantryItems: [PantryItem]

    @State private var previewPayload: RecipePreviewPayload?
    @State private var cookingPayload: RecipePreviewPayload?
    @State private var pendingRecipe: Recipe?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Favorites")
                    .font(AppFont.largeTitle)
                    .foregroundStyle(AppColor.textPrimary)
                    .kerning(-0.8)
                Spacer()
            }
            .padding(.horizontal, AppSpacing.edge)
            .padding(.top, 4)

            if saved.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "heart")
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                    Text("No favorites yet")
                        .font(AppFont.title3)
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Tap the heart on any recipe to save it here.")
                        .font(AppFont.subheadline)
                        .foregroundStyle(AppColor.textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
                Spacer()
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(Array(saved.enumerated()), id: \.element.id) { idx, recipe in
                            CompactRecipeRow(
                                name: recipe.name,
                                subtitle: "\(recipe.totalMinutes) min · \(recipe.difficulty.label)",
                                gradient: RecipeGradient.forIndex(idx),
                                imageData: recipe.heroImageData,
                                trailing: AnyView(
                                    HStack(spacing: 6) {
                                        if let r = bestRating(for: recipe.id) {
                                            HStack(spacing: 2) {
                                                Image(systemName: "star.fill")
                                                    .font(.system(size: 11, weight: .semibold))
                                                Text("\(r)")
                                                    .font(AppFont.text(12, weight: .semibold))
                                            }
                                            .foregroundStyle(AppColor.accent)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .glassEffect(.regular.tint(AppColor.accent.opacity(0.14)), in: Capsule())
                                        }
                                        Button {
                                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                                            recipe.isSaved = false
                                            save(context)
                                        } label: {
                                            Image(systemName: "heart.fill")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(AppColor.accent)
                                                .frame(width: 28, height: 28)
                                                .background(Circle().fill(AppColor.accentTint))
                                        }
                                        .accessibilityLabel("Remove from favorites")
                                    }
                                ),
                                onTap: {
                                    // Tap opens the preview so the user sees what they're
                                    // about to cook. Start cooking happens from the preview.
                                    pendingRecipe = recipe
                                    previewPayload = RecipePreviewPayload(
                                        recipe: RecipeDTO(from: recipe),
                                        imageData: recipe.heroImageData,
                                        gradient: RecipeGradient.forIndex(idx)
                                    )
                                }
                            )
                            .simultaneousGesture(
                                LongPressGesture(minimumDuration: 0.4)
                                    .onEnded { _ in
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                        pendingRecipe = recipe
                                        previewPayload = RecipePreviewPayload(
                                            recipe: RecipeDTO(from: recipe),
                                            imageData: recipe.heroImageData,
                                            gradient: RecipeGradient.forIndex(idx)
                                        )
                                    }
                            )
                        }
                    }
                    .padding(.horizontal, AppSpacing.edge)
                    .padding(.top, 12)
                    .padding(.bottom, 120)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background.ignoresSafeArea())
        .padding(.top, 56)
        // Any favorited recipe missing its hero image (image-gen lost the race when it was
        // first added, or the user favorited from a path that doesn't generate) gets a
        // background regeneration when this tab appears. SwiftData @Query above will
        // auto-rerender the rows as `heroImageData` lands on each Recipe.
        .onAppear {
            HeroImageBackfillService.shared.backfillMissingImages(
                recipes: saved,
                client: env.apiClient,
                context: context
            )
        }
        .onChange(of: saved.count) { _, _ in
            HeroImageBackfillService.shared.backfillMissingImages(
                recipes: saved,
                client: env.apiClient,
                context: context
            )
        }
        .fullScreenCover(item: $previewPayload) { payload in
            RecipePreviewView(
                recipe: payload.recipe,
                imageData: payload.imageData,
                gradient: payload.gradient,
                isFavorite: pendingRecipe?.isSaved ?? true,
                onBack: {
                    previewPayload = nil
                    pendingRecipe = nil
                },
                onToggleFavorite: {
                    if let r = pendingRecipe {
                        r.isSaved.toggle()
                        save(context)
                    }
                },
                onStartCooking: {
                    let p = payload
                    previewPayload = nil
                    // Defer one frame so iOS can dismiss the preview cover before we open
                    // the cook cover (the system can only show one fullScreenCover at a time).
                    DispatchQueue.main.async {
                        cookingPayload = p
                        pendingRecipe = nil
                    }
                },
                activePantryItems: activePantryItems
            )
        }
        .fullScreenCover(item: $cookingPayload) { p in
            CookingModeView(
                recipe: p.recipe,
                heroImageData: p.imageData,
                onClose: { cookingPayload = nil }
            )
        }
    }

    // MARK: - Helpers

    /// Returns the highest star rating from all completed cooks of a given recipe (B1).
    private func bestRating(for recipeID: UUID) -> Int? {
        allSessions
            .filter { $0.recipeID == recipeID && $0.isComplete }
            .compactMap(\.rating)
            .max()
    }
}
