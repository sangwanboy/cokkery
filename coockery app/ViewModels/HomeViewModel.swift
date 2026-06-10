import Foundation
import SwiftData
import Observation

@MainActor
@Observable
final class HomeViewModel {
    var isAnalyzing: Bool = false
    var error: String? = nil
    var detectedIngredients: [IngredientDTO] = [] {
        didSet { persistDetectedIngredients() }
    }
    var suggestedRecipes: [RecipeDTO] = []

    private let env: AppEnvironment

    // UserDefaults key for persisting detected ingredients between launches.
    private static let detectedIngredientsKey = "HomeViewModel.detectedIngredients"

    init(env: AppEnvironment) {
        self.env = env
        // Restore any previously detected ingredients so they survive analyze → later session.
        if let data = UserDefaults.standard.data(forKey: Self.detectedIngredientsKey),
           let restored = try? JSONDecoder().decode([IngredientDTO].self, from: data) {
            self.detectedIngredients = restored
        }
    }

    private func persistDetectedIngredients() {
        if let data = try? JSONEncoder().encode(detectedIngredients) {
            UserDefaults.standard.set(data, forKey: Self.detectedIngredientsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.detectedIngredientsKey)
        }
    }

    /// First half of the original analyze-then-suggest path: detect ingredients in the photo
    /// and store them in `detectedIngredients` for the user to verify / edit before suggest
    /// runs. Returns true on success so the caller can decide whether to advance UI state.
    ///
    /// Guard: if the device is offline, sets `error` and returns false without calling the API.
    @discardableResult
    func analyze(imageData: Data) async -> Bool {
        guard ConnectivityMonitor.shared.isOnline else {
            self.error = "You're offline. Connect to the internet to analyze ingredients."
            return false
        }
        isAnalyzing = true
        error = nil
        defer { isAnalyzing = false }
        do {
            let ingredients = try await env.apiClient.analyzeIngredients(imageData: imageData)
            self.detectedIngredients = ingredients
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Pantry items passed in from HomeView before calling suggestForCurrentIngredients.
    var pantryItemsForContext: [PantryItem] = []
    /// Sessions passed in from HomeView for taste-clause building.
    var sessionsForContext: [CookingSession] = []
    /// Recipes by ID passed in from HomeView for taste-clause building.
    var recipesByIDForContext: [UUID: Recipe] = [:]

    private func buildPromptContext() -> PromptContext {
        let tasteClause = TasteProfileService.shared.tasteClause(
            sessions: sessionsForContext,
            recipesByID: recipesByIDForContext
        )
        let pantryClause = PantryService.shared.pantryClause(items: pantryItemsForContext)
        var planningClause: String? = nil
        if let todaysPlan = DinnerPlanStore.shared.todaysPlan {
            let safeName = StringSanitizer.clean(todaysPlan.recipeName, maxLen: 64)
            planningClause = "The user has already planned \(safeName) for tonight."
        } else if let tomorrowsPlan = DinnerPlanStore.shared.tomorrowsPlan {
            let safeName = StringSanitizer.clean(tomorrowsPlan.recipeName, maxLen: 64)
            planningClause = "The user has already planned \(safeName) for tomorrow night."
        }
        return PromptContext(tasteClause: tasteClause, pantryClause: pantryClause, planningClause: planningClause)
    }

    /// Second half: kick off recipe suggestions for whatever ingredients are currently in
    /// `detectedIngredients` (the user may have added / removed some in the verification step).
    @discardableResult
    func suggestForCurrentIngredients() async -> Bool {
        isAnalyzing = true
        error = nil
        defer { isAnalyzing = false }
        do {
            let context = buildPromptContext()
            self.suggestedRecipes = try await env.apiClient.suggestRecipes(ingredients: detectedIngredients, context: context)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Type-a-dish path: the user typed what they want to cook (e.g. "pasta carbonara")
    /// instead of taking a photo. Skips the ingredient-detection step and goes straight to
    /// recipe suggestions for that dish.
    func suggestForDish(_ name: String) async {
        isAnalyzing = true
        error = nil
        defer { isAnalyzing = false }
        do {
            self.detectedIngredients = []
            self.suggestedRecipes = try await env.apiClient.suggestRecipesForDish(name)
        } catch {
            self.error = error.localizedDescription
        }
    }

}
