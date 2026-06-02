import SwiftUI
import SwiftData

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppEnvironment.self) private var env
    @Query(sort: \CookingSession.startedAt, order: .reverse)
    private var sessions: [CookingSession]
    /// Every persisted Recipe — used to look up `heroImageData` for each session row
    /// and to backfill missing images for the recipes shown in history.
    @Query private var allRecipes: [Recipe]

    /// Drives the recipe-preview cover. Set when the user taps any history row whose
    /// underlying Recipe is still persisted. Sessions whose recipe was deleted fall
    /// back to the unavailable alert (see `showMissingRecipeAlert`).
    @State private var previewPayload: RecipePreviewPayload?
    /// Drives the cooking cover after the preview's Start Cooking is tapped.
    @State private var cookingPayload: RecipePreviewPayload?
    /// Tracked alongside the preview so the favorite toggle in the preview can mutate
    /// the right SwiftData model.
    @State private var pendingRecipe: Recipe?
    /// Surfaces a friendly explanation when a history row points at a recipe that's
    /// no longer in the store (e.g., the user wiped favorites + the session was the
    /// only remaining reference).
    @State private var showMissingRecipeAlert = false

    private var recipeByID: [UUID: Recipe] {
        Dictionary(uniqueKeysWithValues: allRecipes.map { ($0.id, $0) })
    }

    /// Recipes referenced by visible sessions (de-duplicated). Drives the backfill task.
    private var historyRecipes: [Recipe] {
        var seen: Set<UUID> = []
        var ordered: [Recipe] = []
        for session in sessions {
            guard !seen.contains(session.recipeID), let r = recipeByID[session.recipeID] else { continue }
            seen.insert(session.recipeID)
            ordered.append(r)
        }
        return ordered
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("History")
                    .font(AppFont.largeTitle)
                    .foregroundStyle(AppColor.textPrimary)
                    .kerning(-0.8)
                Spacer()
            }
            .padding(.horizontal, AppSpacing.edge)
            .padding(.top, 4)

            if sessions.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                    Text("Nothing here yet")
                        .font(AppFont.title3)
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Recipes you've cooked will appear here so you can re-cook them.")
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
                        ForEach(Array(sessions.enumerated()), id: \.element.id) { idx, session in
                            CompactRecipeRow(
                                name: session.recipeName,
                                subtitle: session.startedAt.formatted(date: .abbreviated, time: .shortened),
                                gradient: RecipeGradient.forIndex(idx),
                                icon: session.isComplete ? "checkmark.circle.fill" : "clock.fill",
                                imageData: recipeByID[session.recipeID]?.heroImageData,
                                trailing: AnyView(
                                    MatchPill(
                                        text: session.isComplete ? "Done" : "Paused",
                                        tone: session.isComplete ? .green : .amber
                                    )
                                ),
                                onTap: {
                                    openPreview(for: session, gradient: RecipeGradient.forIndex(idx))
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
        // Any persisted Recipe referenced by a history session that's missing its hero
        // image gets a background regeneration when this tab appears. SwiftData @Query
        // above causes rows to re-render as `heroImageData` lands on each Recipe.
        .onAppear {
            HeroImageBackfillService.shared.backfillMissingImages(
                recipes: historyRecipes,
                client: env.apiClient,
                context: context
            )
        }
        .onChange(of: sessions.count) { _, _ in
            HeroImageBackfillService.shared.backfillMissingImages(
                recipes: historyRecipes,
                client: env.apiClient,
                context: context
            )
        }
        .fullScreenCover(item: $previewPayload) { payload in
            RecipePreviewView(
                recipe: payload.recipe,
                imageData: payload.imageData,
                gradient: payload.gradient,
                isFavorite: pendingRecipe?.isSaved ?? false,
                onBack: {
                    previewPayload = nil
                    pendingRecipe = nil
                },
                onToggleFavorite: {
                    if let r = pendingRecipe {
                        r.isSaved.toggle()
                        try? context.save()
                    }
                },
                onStartCooking: {
                    let p = payload
                    previewPayload = nil
                    // Defer one frame so iOS can dismiss the preview cover before we open
                    // the cook cover (the system shows only one fullScreenCover at a time).
                    DispatchQueue.main.async {
                        cookingPayload = p
                        pendingRecipe = nil
                    }
                }
            )
        }
        .fullScreenCover(item: $cookingPayload) { p in
            CookingModeView(
                recipe: p.recipe,
                heroImageData: p.imageData,
                onClose: { cookingPayload = nil }
            )
        }
        .alert("Recipe unavailable", isPresented: $showMissingRecipeAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("This recipe is no longer saved on this device, so it can't be re-opened. Cook it again from the camera or chat to bring it back.")
        }
    }

    /// Look up the persisted Recipe for a session and present the preview. If the
    /// underlying Recipe was deleted, surface an explanation instead of silently
    /// doing nothing (which is what the History tab used to do).
    private func openPreview(for session: CookingSession, gradient: [Color]) {
        guard let recipe = recipeByID[session.recipeID] else {
            showMissingRecipeAlert = true
            return
        }
        pendingRecipe = recipe
        previewPayload = RecipePreviewPayload(
            recipe: RecipeDTO(from: recipe),
            imageData: recipe.heroImageData,
            gradient: gradient
        )
    }
}
