import Testing
import XCTest
import Foundation
@testable import coockery_app

// MARK: - CookingViewModelTests
//
// Tests for CookingViewModel. All use a local _LocalCookingClient stub — no network required.
// The test recipe is MockRecipes.lemonGarlicPasta (8 steps).

@MainActor
struct CookingViewModelTests {

    // MARK: - Factory

    /// Builds a CookingViewModel backed by _LocalCookingClient with lemonGarlicPasta (8 steps).
    private func makeVM() -> CookingViewModel {
        let env = AppEnvironment(testClient: _LocalCookingClient())
        return CookingViewModel(recipe: MockRecipes.lemonGarlicPasta, env: env)
    }

    // MARK: - Tests

    @Test func advanceStepIncrementsIndex() {
        let vm = makeVM()
        let before = vm.currentStepIndex
        vm.advanceStep()
        #expect(vm.currentStepIndex == before + 1)
        #expect(vm.isComplete == false)
        #expect(vm.showCompletion == false)
    }

    @Test func advancePastLastSetsComplete() {
        let vm = makeVM()
        // lemonGarlicPasta has 8 steps — advance 8 times (from index 0) to land past the end.
        let stepCount = MockRecipes.lemonGarlicPasta.steps.count
        for _ in 0..<stepCount {
            vm.advanceStep()
        }
        #expect(vm.isComplete == true)
        #expect(vm.showCompletion == true)
    }

    @Test func handleDonenessDoneAdvances() {
        let vm = makeVM()
        let before = vm.currentStepIndex
        vm.handleDoneness(.done(advice: nil))
        #expect(vm.currentStepIndex == before + 1)
        #expect(vm.showDonenessCheck == false)
    }

    @Test func handleDonenessNeedsMoreDoesNotAdvance() {
        let vm = makeVM()
        // Advance to a step with a timer (step index 2 has timerSeconds=90 in lemonGarlicPasta).
        vm.advanceStep()
        vm.advanceStep()
        #expect(vm.currentStep.timerSeconds > 0)
        let stepBefore = vm.currentStepIndex
        // needsMoreTime should NOT advance; it extends the timer.
        vm.handleDoneness(.needsMoreTime(seconds: 30, advice: "Needs more time"))
        #expect(vm.currentStepIndex == stepBefore, "needsMoreTime must not advance the step")
        #expect(vm.showDonenessCheck == false)
    }

    @Test func matchedAndMissingArraysPresent() {
        // Structural: the RecipeDTO from MockRecipes carries both arrays.
        let recipe = MockRecipes.lemonGarlicPasta
        #expect(!recipe.matchedIngredients.isEmpty, "matchedIngredients should be present")
        #expect(!recipe.missingIngredients.isEmpty, "missingIngredients should be present")
    }

    // MARK: - CookingSession.status tests (WP9)

    @Test func sessionStatusInProgress() {
        let s = CookingSession(recipeID: UUID(), recipeName: "Test")
        // isComplete=false, endedAt=nil → .inProgress
        #expect(s.status == .inProgress)
    }

    @Test func sessionStatusAbandoned() {
        let s = CookingSession(recipeID: UUID(), recipeName: "Test")
        s.endedAt = .now
        // isComplete=false, endedAt!=nil → .abandoned
        #expect(s.status == .abandoned)
    }

    @Test func sessionStatusDone() {
        let s = CookingSession(recipeID: UUID(), recipeName: "Test")
        s.isComplete = true
        s.endedAt = .now
        // isComplete=true → .done (regardless of endedAt)
        #expect(s.status == .done)
    }
}

// MARK: - Local cooking stub (used only by this test file)

private final class _LocalCookingClient: AIClientProtocol, @unchecked Sendable {
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] {
        return [IngredientDTO(name: "tomato", confidence: 0.9)]
    }
    func suggestRecipes(ingredients: [IngredientDTO], context: PromptContext) async throws -> [RecipeDTO] {
        return MockRecipes.sample
    }
    func suggestRecipesForDish(_ dishName: String) async throws -> [RecipeDTO] {
        return MockRecipes.sample
    }
    func checkDoneness(imageData: Data, step: CookingStepDTO, recipeName: String) async throws -> DonenessResult {
        return .done(advice: nil)
    }
    func chatStream(messages: [ChatTurn], recipeName: String, step: CookingStepDTO, totalSteps: Int) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield("Looks good!")
            continuation.finish()
        }
    }
    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply {
        RecipeChatReply(reply: "Here are some ideas.", recipes: MockRecipes.sample)
    }
    func generateDishImage(recipe: RecipeDTO) async throws -> Data {
        throw AIClientError.invalidResponse
    }
}
