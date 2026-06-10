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

    // MARK: - WP8 additions

    /// When the connectivity monitor reports offline, analyze() must return false and set an
    /// error WITHOUT calling the API client. We verify by using a _LocalFailingClient so that
    /// any real API call would also throw and the test would still fail if the guard is absent.
    @Test func analyzeWhenOfflineSetsError() async {
        // Drive ConnectivityMonitor to offline state for this test.
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = false
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        _LocalOfflineTrackingClient.wasCalled = false
        let env = AppEnvironment(testClient: _LocalOfflineTrackingClient())
        let vm = HomeViewModel(env: env)
        let success = await vm.analyze(imageData: Data())
        #expect(success == false)
        #expect(vm.error != nil, "An offline error message should be set")
        #expect(!vm.isAnalyzing, "isAnalyzing must be false after early-return")
        // The API client should NOT have been called.
        #expect(!_LocalOfflineTrackingClient.wasCalled, "analyzeIngredients must not be called when offline")
    }

    /// Detected ingredients are written to UserDefaults on `analyze` success and restored
    /// when a new HomeViewModel is created. We use a mock client that returns a known list.
    @Test func detectedIngredientsPersistAndRestore() async {
        // Clean up before and after.
        let key = "HomeViewModel.detectedIngredients"
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }

        // Ensure the connectivity guard passes for this test.
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let client = _LocalKnownIngredientsClient()
        let env = AppEnvironment(testClient: client)
        let vm1 = HomeViewModel(env: env)
        let success = await vm1.analyze(imageData: Data())
        #expect(success)
        #expect(!vm1.detectedIngredients.isEmpty, "Mock should return at least 1 ingredient")

        // A NEW HomeViewModel should restore the same list from UserDefaults.
        let vm2 = HomeViewModel(env: env)
        #expect(vm2.detectedIngredients.count == vm1.detectedIngredients.count,
                "Restored ingredient count should match the saved count")
        #expect(vm2.detectedIngredients.map(\.name) == vm1.detectedIngredients.map(\.name),
                "Restored ingredient names should match")
    }
}

// MARK: - Local failing stub (used only by analyzeErrorPath)

/// Throws AIClientError.invalidResponse on every call. Defined here to avoid
/// introducing a shared test file just for error-path coverage.
private final class _LocalFailingClient: AIClientProtocol, @unchecked Sendable {
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] {
        throw AIClientError.invalidResponse
    }
    func suggestRecipes(ingredients: [IngredientDTO], context: PromptContext) async throws -> [RecipeDTO] {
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

// MARK: - Offline tracking stub (WP8: analyzeWhenOfflineSetsError)

/// Records whether analyzeIngredients was called; used to verify the offline guard
/// short-circuits before calling the API.
private final class _LocalOfflineTrackingClient: AIClientProtocol, @unchecked Sendable {
    static var wasCalled = false
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] {
        _LocalOfflineTrackingClient.wasCalled = true
        throw AIClientError.invalidResponse
    }
    func suggestRecipes(ingredients: [IngredientDTO], context: PromptContext) async throws -> [RecipeDTO] {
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

// MARK: - Known-ingredients stub (WP8: detectedIngredientsPersistAndRestore)

/// Returns a fixed list of ingredients on analyzeIngredients; all other calls throw.
private final class _LocalKnownIngredientsClient: AIClientProtocol, @unchecked Sendable {
    static let knownIngredients = [
        IngredientDTO(name: "tomato"),
        IngredientDTO(name: "garlic"),
        IngredientDTO(name: "olive oil")
    ]
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] {
        return Self.knownIngredients
    }
    func suggestRecipes(ingredients: [IngredientDTO], context: PromptContext) async throws -> [RecipeDTO] {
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
