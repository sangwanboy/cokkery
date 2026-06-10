import Testing
import Foundation
@testable import coockery_app

@Suite("PantryContextTests")
@MainActor
struct PantryContextTests {

    // MARK: - PromptContext

    @Test func emptyContextHasNoClauses() {
        let ctx = PromptContext()
        #expect(ctx.tasteClause == nil)
        #expect(ctx.pantryClause == nil)
    }

    @Test func contextWithPantryClauseBuildsCorrectly() {
        let items = [
            PantryItem(name: "spinach", category: .produce),
            PantryItem(name: "chicken", category: .protein),
        ]
        let clause = PantryService.shared.pantryClause(items: items)
        let ctx = PromptContext(pantryClause: clause)
        #expect(ctx.pantryClause != nil)
        #expect(ctx.pantryClause!.contains("spinach"))
    }

    // MARK: - suggestRecipes mock path (structural: verifies protocol conformance)

    @Test func mockClientSuggestRecipesAcceptsPromptContext() async throws {
        let client = _PantryContextTestStub()
        let ingredients = [IngredientDTO(name: "tomato", confidence: 0.9)]
        let context = PromptContext(
            tasteClause: "User likes Italian cooking.",
            pantryClause: "User has: tomato, garlic, olive oil."
        )
        let recipes = try await client.suggestRecipes(ingredients: ingredients, context: context)
        #expect(!recipes.isEmpty)
    }

    // MARK: - isAlmostThereWith

    @Test func isAlmostThereWhenOnlyOneIngredientMissing() {
        let recipe = RecipeDTO(
            name: "Pasta",
            summary: "Quick pasta",
            totalMinutes: 20,
            matchedIngredients: ["pasta", "garlic"],
            missingIngredients: ["parmesan"]
        )
        let pantryItems = [
            PantryItem(name: "pasta", category: .pantryStaple),
            PantryItem(name: "garlic", category: .produce),
        ]
        #expect(recipe.isAlmostThereWith(pantryItems: pantryItems) == true)
    }

    @Test func notAlmostThereWhenThreeIngredientsMissing() {
        let recipe = RecipeDTO(
            name: "Risotto",
            summary: "Classic risotto",
            totalMinutes: 40,
            matchedIngredients: ["arborio rice"],
            missingIngredients: ["parmesan", "white wine", "shallots"]
        )
        let pantryItems = [PantryItem(name: "arborio rice", category: .pantryStaple)]
        #expect(recipe.isAlmostThereWith(pantryItems: pantryItems) == false)
    }

    @Test func pantryItemsCoverMissingIngredientReducesThreshold() {
        let recipe = RecipeDTO(
            name: "Salad",
            summary: "Simple salad",
            totalMinutes: 10,
            matchedIngredients: ["spinach"],
            missingIngredients: ["olive oil", "lemon"]
        )
        let pantryItems = [
            PantryItem(name: "spinach", category: .produce),
            PantryItem(name: "olive oil", category: .pantryStaple),  // covers one missing
        ]
        // Only "lemon" is truly missing — threshold 2 still satisfied
        #expect(recipe.isAlmostThereWith(pantryItems: pantryItems) == true)
    }

    // MARK: - Live API structural test (network-gated)

    @Test(.enabled(if: quickNetworkAvailable()))
    func suggestRecipesWithPantryContextReturnsRecipes() async throws {
        let env = makeRealEnv()
        let ingredients = [
            IngredientDTO(name: "spinach", confidence: 0.9),
            IngredientDTO(name: "garlic", confidence: 0.85),
            IngredientDTO(name: "chicken thighs", confidence: 0.92),
        ]
        let pantryItems = [
            PantryItem(name: "olive oil", category: .pantryStaple),
            PantryItem(name: "lemon", category: .produce,
                       addedAt: Calendar.current.date(byAdding: .day, value: -2, to: .now)!,
                       estimatedShelfLifeDays: 7),
        ]
        let pantryClause = PantryService.shared.pantryClause(items: pantryItems)
        let context = PromptContext(pantryClause: pantryClause)
        let recipes = try await env.apiClient.suggestRecipes(ingredients: ingredients, context: context)
        // Structural: at least one recipe returned, and one recipe uses a pantry item
        #expect(!recipes.isEmpty)
        #expect(recipes.allSatisfy { !$0.name.isEmpty })
        // At least one recipe should mention olive oil or lemon in matched or missing
        let allIngredients = recipes.flatMap { $0.matchedIngredients + $0.missingIngredients }
        #expect(allIngredients.contains(where: { $0.lowercased().contains("olive") || $0.lowercased().contains("lemon") }))
    }
}

// MARK: - Local protocol-conformance stub (zero network)

/// Minimal AIClientProtocol conformer for the mock path test — uses MockRecipes.sample.
private final class _PantryContextTestStub: AIClientProtocol, @unchecked Sendable {
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] {
        return [IngredientDTO(name: "tomato", confidence: 0.9)]
    }
    func suggestRecipes(ingredients: [IngredientDTO], context: PromptContext) async throws -> [RecipeDTO] {
        try await Task.sleep(for: .milliseconds(10))
        return Array(MockRecipes.sample.prefix(3))
    }
    func suggestRecipesForDish(_ dishName: String) async throws -> [RecipeDTO] {
        return MockRecipes.sample
    }
    func checkDoneness(imageData: Data, step: CookingStepDTO, recipeName: String) async throws -> DonenessResult {
        return .done(advice: nil)
    }
    func chatStream(messages: [ChatTurn], recipeName: String, step: CookingStepDTO, totalSteps: Int) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in continuation.finish() }
    }
    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply {
        RecipeChatReply(reply: "Here are some ideas.", recipes: MockRecipes.sample)
    }
    func generateDishImage(recipe: RecipeDTO) async throws -> Data {
        throw AIClientError.invalidResponse
    }
}
