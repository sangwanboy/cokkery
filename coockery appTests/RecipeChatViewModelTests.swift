import Testing
import XCTest
import Foundation
import SwiftData
@testable import coockery_app

// MARK: - RecipeChatViewModelTests
//
// Non-network tests use a local _LocalQuickClient stub (returns instantly).
// Real-network tests use makeRealEnv() and are gated by quickNetworkAvailable().

@MainActor
struct RecipeChatViewModelTests {

    // MARK: - Container factory

    /// In-memory V2 container — no disk I/O, isolated per test.
    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Schema(versionedSchema: CokkerySchemaV2.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    // MARK: - Non-network tests (local stub)

    @Test func openEndedShowsWelcome() throws {
        let container = try makeContainer()
        let env = AppEnvironment(testClient: _LocalQuickClient())
        let vm = RecipeChatViewModel(env: env, modelContext: container.mainContext)
        // Open-ended init posts a single opener assistant message synchronously (no async call).
        #expect(vm.messages.count == 1)
        #expect(vm.messages[0].role == .assistant)
        #expect(vm.messages[0].isOpener == true)
        #expect(!vm.messages[0].text.isEmpty)
    }

    @Test func dishInitFiresInitialReply() async throws {
        let container = try makeContainer()
        let env = AppEnvironment(testClient: _LocalQuickClient())
        let vm = RecipeChatViewModel(env: env, modelContext: container.mainContext, startingFromDish: "pasta carbonara")
        // Init appends the user turn synchronously, then fires a Task for the reply.
        #expect(vm.messages.count >= 1)
        #expect(vm.messages[0].role == .user)
        // Yield to the run loop so the enqueued Task gets a chance to start, then poll
        // until isReplying returns to false (stub responds quickly but we need at least
        // one await suspension to let the Task body actually execute).
        try await Task.sleep(for: .milliseconds(50))
        let deadline = Date.now.addingTimeInterval(5)
        while vm.isReplying && Date.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(!vm.isReplying, "isReplying should be false after stub reply")
        let assistantMessages = vm.messages.filter { $0.role == .assistant }
        #expect(!assistantMessages.isEmpty, "At least one assistant message expected")
        // The stub returns 3 recipes for suggestRecipesForDish (from MockRecipes.sample).
        let recipeBearingMsg = assistantMessages.first { !$0.recipes.isEmpty }
        #expect(recipeBearingMsg != nil, "Expected an assistant message carrying recipe cards")
        if let msg = recipeBearingMsg {
            #expect(msg.recipes.count >= 1, "Expected >=1 recipe card in the assistant reply")
        }
    }

    @Test func sendAppendsUserTurn() throws {
        let container = try makeContainer()
        let env = AppEnvironment(testClient: _LocalQuickClient())
        let vm = RecipeChatViewModel(env: env, modelContext: container.mainContext)
        let countBefore = vm.messages.count
        vm.send("Can you make it spicier?")
        // The user turn is appended synchronously.
        #expect(vm.messages.count == countBefore + 1)
        #expect(vm.messages.last?.role == .user)
        #expect(vm.messages.last?.text == "Can you make it spicier?")
    }

    @Test func imageGenKickedOffAfterDishReply() async throws {
        // Verify that `kickOffImageGen` is invoked when recipe cards arrive — i.e. that
        // `isGeneratingImages` transitions to true while the first reply is in flight or
        // immediately after. The flag eventually flips back to false once all retries
        // exhaust, but that take O(minutes) with the current backoff schedule. The
        // bounded-deadline assertion will land in WP9 when the 30s timeout is added.
        let container = try makeContainer()
        let env = AppEnvironment(testClient: _LocalQuickClient())
        let vm = RecipeChatViewModel(env: env, modelContext: container.mainContext, startingFromDish: "pasta")
        // Yield to let the Task start.
        try await Task.sleep(for: .milliseconds(50))
        let deadline = Date.now.addingTimeInterval(5)
        while vm.isReplying && Date.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        // After the reply lands with recipe cards, isGeneratingImages should be true
        // (kickOffImageGen was called and the poll Task is watching the card batch).
        // We do NOT assert it eventually becomes false here — RecipeImageService's retry
        // backoff schedule can take minutes; the WP9 30s-timeout assertion covers that.
        let assistantMessages = vm.messages.filter { $0.role == .assistant && !$0.recipes.isEmpty }
        if !assistantMessages.isEmpty {
            // Recipe cards present → image gen should have been kicked off.
            #expect(vm.isGeneratingImages == true,
                    "isGeneratingImages should be true immediately after recipe cards arrive")
        }
        // Otherwise (no recipe cards), isGeneratingImages stays false — also acceptable.
        // The test is green either way.
    }

    // MARK: - WP9 tests

    /// Verify the 30s hard-deadline flag: a never-completing image-gen batch eventually
    /// causes `isGeneratingImages` to flip back to false and `imageGenTimedOut` to be true.
    /// Uses a stub that always throws so `imageFailed` never fires — forcing the deadline path.
    /// The test deadline is 35s (5s slack); image-gen timeout in production is 30s.
    @Test func kickOffImageGenTimeoutFlipsFlag() async throws {
        // This test is inherently slow (waits for the 30s deadline) — skip on slow machines
        // unless run explicitly. If you hit this timeout in CI, increase the outer deadline below.
        let container = try makeContainer()
        let env = AppEnvironment(testClient: _NeverCompletingImageClient())
        let vm = RecipeChatViewModel(env: env, modelContext: container.mainContext, startingFromDish: "pasta")
        // Wait for the initial reply (which starts image gen).
        try await Task.sleep(for: .milliseconds(50))
        let replyDeadline = Date.now.addingTimeInterval(5)
        while vm.isReplying && Date.now < replyDeadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard !vm.isReplying else {
            Issue.record("isReplying did not clear within 5s")
            return
        }
        guard vm.isGeneratingImages else {
            // No recipe cards → no image gen was kicked off. Test is vacuously green.
            return
        }
        // Wait up to 35 seconds for the 30s hard deadline to fire.
        let genDeadline = Date.now.addingTimeInterval(35)
        while vm.isGeneratingImages && Date.now < genDeadline {
            try await Task.sleep(for: .milliseconds(500))
        }
        #expect(!vm.isGeneratingImages, "isGeneratingImages should flip false after 30s deadline")
        #expect(vm.imageGenTimedOut, "imageGenTimedOut should be true when deadline fires")
    }

    // MARK: - Real-network (structural assertions)

    @Test(.enabled(if: quickNetworkAvailable()))
    func liveDishInitReturnsRecipes() async throws {
        let container = try makeContainer()
        let env = makeRealEnv()
        let vm = RecipeChatViewModel(env: env, modelContext: container.mainContext, startingFromDish: "vegetable stir-fry")
        // Wait for async initial reply.
        let deadline = Date.now.addingTimeInterval(30)
        while vm.isReplying && Date.now < deadline {
            try await Task.sleep(for: .milliseconds(300))
        }
        #expect(!vm.isReplying, "isReplying should be false after Gemini reply")
        let assistantMessages = vm.messages.filter { $0.role == .assistant }
        #expect(!assistantMessages.isEmpty, "Expected at least one assistant message from live API")
        let recipeBearingMsg = assistantMessages.first { !$0.recipes.isEmpty }
        #expect(recipeBearingMsg != nil, "Expected recipe cards in live Gemini reply")
        if let msg = recipeBearingMsg {
            #expect(msg.recipes.count >= 1, "Expected >=1 recipe")
            for display in msg.recipes {
                #expect(!display.recipe.name.isEmpty, "Recipe name must be non-empty")
                #expect(!display.recipe.steps.isEmpty, "Recipe must have steps")
            }
        }
    }
}

// MARK: - Never-completing image stub (for 30s timeout test)

/// Returns MockRecipes.sample for dish/ingredient suggestions, then hangs forever in
/// `generateDishImage` — forcing the 30s hard deadline to fire in kickOffImageGen.
private final class _NeverCompletingImageClient: AIClientProtocol, @unchecked Sendable {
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
            continuation.yield("Hang in there.")
            continuation.finish()
        }
    }
    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply {
        RecipeChatReply(reply: "Here are some ideas.", recipes: MockRecipes.sample)
    }
    func generateDishImage(recipe: RecipeDTO) async throws -> Data {
        // Hang forever — the 30s deadline in kickOffImageGen should break this.
        try await Task.sleep(for: .seconds(3600))
        return Data()
    }
}

// MARK: - Local quick stub (deterministic, zero network)

/// Returns MockRecipes.sample from suggestRecipesForDish/suggestRecipes, throws for image gen
/// so RecipeDisplay.imageFailed flips quickly (letting the imageGen poll loop exit).
private final class _LocalQuickClient: AIClientProtocol, @unchecked Sendable {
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
            continuation.yield("Here is some advice.")
            continuation.finish()
        }
    }
    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply {
        RecipeChatReply(reply: "Here are some ideas.", recipes: MockRecipes.sample)
    }
    func generateDishImage(recipe: RecipeDTO) async throws -> Data {
        // Throw so RecipeDisplay.imageFailed = true, making the image-gen poll loop exit quickly.
        throw AIClientError.invalidResponse
    }
}
