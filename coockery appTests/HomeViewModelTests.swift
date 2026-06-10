import Testing
import XCTest
import Foundation
@testable import coockery_app

// MARK: - HomeViewModelTests
//
// All network-backed tests use makeRealEnv() (real Gemini API) and are gated by
// quickNetworkAvailable() so they skip gracefully in CI / offline / no-credential runs.
// The error-path test uses a local FailingAIClient stub that throws immediately.

@MainActor
struct HomeViewModelTests {

    // MARK: - Real-network (structural assertions)

    @Test(.enabled(if: quickNetworkAvailable()))
    func analyzeSuccessPopulatesDetected() async {
        let env = makeRealEnv()
        let vm = HomeViewModel(env: env)
        guard let imageData = TestFixtures.vegetables else {
            XCTFail("vegetables.jpg fixture not found")
            return
        }
        let success = await vm.analyze(imageData: imageData)
        #expect(success, "analyzeIngredients should succeed with the real Vertex API")
        // Structural: at least 1 ingredient returned.
        #expect(!vm.detectedIngredients.isEmpty, "Expected >=1 detected ingredient from vegetables.jpg")
        // All names should be non-empty lowercase-ish strings.
        let allNonEmpty = vm.detectedIngredients.allSatisfy { !$0.name.isEmpty }
        #expect(allNonEmpty, "All ingredient names should be non-empty")
        #expect(vm.isAnalyzing == false, "isAnalyzing must be false after analyze() returns")
        #expect(vm.error == nil, "No error expected on success path")
    }

    @Test(.enabled(if: quickNetworkAvailable()))
    func suggestForCurrentIngredients() async {
        let env = makeRealEnv()
        let vm = HomeViewModel(env: env)
        guard let imageData = TestFixtures.vegetables else {
            XCTFail("vegetables.jpg fixture not found")
            return
        }
        let analyzed = await vm.analyze(imageData: imageData)
        #expect(analyzed, "analyzeIngredients must succeed before suggest")
        let suggested = await vm.suggestForCurrentIngredients()
        #expect(suggested, "suggestRecipes should succeed with real Vertex API")
        // Structural: at least 1 recipe, non-empty title and steps.
        #expect(!vm.suggestedRecipes.isEmpty, "Expected >=1 recipe suggestion")
        for recipe in vm.suggestedRecipes {
            #expect(!recipe.name.isEmpty, "Recipe name should not be empty")
            #expect(!recipe.steps.isEmpty, "Recipe should have at least one step")
        }
        #expect(vm.isAnalyzing == false)
        // matched and missing arrays present (may be empty if API didn't fill them in).
        // Just assert the fields exist — no structural requirement on their content.
        _ = vm.suggestedRecipes.map { ($0.matchedIngredients, $0.missingIngredients) }
    }

    // MARK: - Error path (local stub — no network required)

    @Test func analyzeErrorPath() async {
        let env = AppEnvironment(testClient: _LocalFailingClient())
        let vm = HomeViewModel(env: env)
        let success = await vm.analyze(imageData: Data())
        #expect(success == false)
        #expect(vm.error != nil)
        #expect(vm.detectedIngredients.isEmpty)
        #expect(vm.isAnalyzing == false)
    }
}

// MARK: - Local failing stub (used only by analyzeErrorPath)

/// Throws AIClientError.invalidResponse on every call. Defined here to avoid
/// introducing a shared test file just for error-path coverage.
private final class _LocalFailingClient: AIClientProtocol, @unchecked Sendable {
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] {
        throw AIClientError.invalidResponse
    }
    func suggestRecipes(ingredients: [IngredientDTO]) async throws -> [RecipeDTO] {
        throw AIClientError.invalidResponse
    }
    func suggestRecipesForDish(_ dishName: String) async throws -> [RecipeDTO] {
        throw AIClientError.invalidResponse
    }
    func checkDoneness(imageData: Data, step: CookingStepDTO, recipeName: String) async throws -> DonenessResult {
        throw AIClientError.invalidResponse
    }
    func chatStream(messages: [ChatTurn], recipeName: String, step: CookingStepDTO, totalSteps: Int) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: AIClientError.invalidResponse)
        }
    }
    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply {
        throw AIClientError.invalidResponse
    }
    func generateDishImage(recipe: RecipeDTO) async throws -> Data {
        throw AIClientError.invalidResponse
    }
}
