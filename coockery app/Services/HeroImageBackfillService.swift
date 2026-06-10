import Foundation
import SwiftData

/// Backfills missing hero images on persisted `Recipe` models.
///
/// Use case: when a recipe was saved to SwiftData (favorited, cooked) but never got its
/// Gemini-generated hero image — usually because the image-gen task lost the race against
/// the user advancing into the cooking flow, or Vertex rate-limited the burst. This service
/// notices `Recipe.heroImageData == nil` and regenerates on demand from any surface that
/// shows persisted recipes (Favorites tab, History tab).
@MainActor
final class HeroImageBackfillService {
    static let shared = HeroImageBackfillService()
    private init() {}

    /// Kick off background image generation for every recipe in `recipes` that has no hero
    /// image yet. Delegates to `RecipeImageService.shared.enqueue(...)` so all hero-image
    /// generation across the app shares one global throttle and one in-flight dedup set.
    /// `RecipeImageService` writes the bytes back to the persisted `Recipe` automatically
    /// via its existing back-write step, so SwiftData `@Query` observers in the calling
    /// view auto-rerender as images land.
    func backfillMissingImages(
        recipes: [Recipe],
        client: AIClientProtocol,
        context: ModelContext
    ) {
        let missing = recipes.filter { $0.heroImageData == nil }
        guard !missing.isEmpty else { return }
        for recipe in missing {
            let dto = RecipeDTO(from: recipe)
            let display = RecipeDisplay(recipe: dto)
            RecipeImageService.shared.enqueue(for: display, client: client, context: context, priority: .backfill)
        }
    }
}
