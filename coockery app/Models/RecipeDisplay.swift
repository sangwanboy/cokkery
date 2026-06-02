import Foundation
import Observation

/// Reference-type wrapper around a `RecipeDTO` so we can asynchronously fill in a
/// hero `imageData` after the recipe is rendered. `@Observable` means SwiftUI re-renders
/// any view reading `imageData` once it changes.
@MainActor
@Observable
final class RecipeDisplay: Identifiable {
    let id: UUID
    let recipe: RecipeDTO
    var imageData: Data?
    var imageFailed: Bool = false
    /// Last error string from a failed `generateDishImage` attempt — surfaced on the failed
    /// card so users (and bug reports) can see the actual cause, not a generic "Retry photo."
    var lastErrorMessage: String?

    init(recipe: RecipeDTO, imageData: Data? = nil) {
        self.id = recipe.id
        self.recipe = recipe
        self.imageData = imageData
    }
}
