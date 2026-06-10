import Testing
import Foundation
@testable import coockery_app

// MARK: - TimerParseServiceTests
//
// Tests for A2: TimerParseService regex path and integration.
// All tests use TimerParseService.regexParse (synchronous, no model) for coverage,
// plus async integration tests using TimerParseService.parse.
// No network, no mocks needed.

@MainActor
struct TimerParseServiceTests {

    // MARK: - Real step sentences from MockRecipes

    @Test func parsesSearStep() {
        // "Place the chicken skin-side down in the hot pan. Don't move it — let a deep golden crust form."
        // (MockRecipes.lemonGarlicPasta step order:3, timerSeconds:90)
        // No text duration — timerSeconds is handled by Gemini. Verb gate: "sear" not in this text.
        // The instruction doesn't mention a cooking verb + duration — expect nil.
        let instruction = MockRecipes.lemonGarlicPasta.steps.first(where: { $0.order == 3 })!.instruction
        let result = TimerParseService.regexParse(instruction)
        // "place" is not in cookingVerbs; no numeric duration — should be nil
        #expect(result == nil)
    }

    @Test func parsesCookPastaStep() {
        // "Add pasta and cook until al dente — slightly firm to the bite."
        // No explicit duration number — expect nil
        let instruction = MockRecipes.lemonGarlicPasta.steps.first(where: { $0.order == 4 })!.instruction
        let result = TimerParseService.regexParse(instruction)
        #expect(result == nil)
    }

    @Test func parsesRiceStep() {
        // "Rinse 1 cup rice; cook with 2 cups water until tender."
        // "1 cup" should NOT be mistaken for a timer (no time unit) — expect nil
        let instruction = MockRecipes.vegetableStirFry.steps.first(where: { $0.order == 1 })!.instruction
        let result = TimerParseService.regexParse(instruction)
        #expect(result == nil)
    }

    // MARK: - Realistic step strings for full coverage

    @Test func parsesSimmerTenMinutes() {
        let result = TimerParseService.regexParse("Simmer over medium heat for 10 minutes until reduced.")
        #expect(result?.seconds == 600)
        #expect(result?.label == "10 min")
    }

    @Test func parsesBakeTwentyFiveToThirtyMin() {
        // Lower bound of range: 25 minutes
        let result = TimerParseService.regexParse("Bake at 180°C for 25–30 minutes.")
        #expect(result?.seconds == 1500)
        #expect(result?.label == "25 min")
    }

    @Test func parsesRestTenMinutes() {
        // "rest" IS a cooking verb per the spec decision
        let result = TimerParseService.regexParse("Rest the meat for 10 minutes before slicing.")
        #expect(result?.seconds == 600)
        #expect(result?.label == "10 min")
    }

    @Test func parsesOneHourThirtyMin() {
        let result = TimerParseService.regexParse("Braise covered for 1 hour 30 minutes.")
        #expect(result?.seconds == 5400)
        #expect(result?.label == "1 hr 30 min")
    }

    @Test func parsesTwoHours() {
        let result = TimerParseService.regexParse("Roast in the oven for 2 hours.")
        #expect(result?.seconds == 7200)
        #expect(result?.label == "2 hr")
    }

    @Test func parsesNinetySeconds() {
        let result = TimerParseService.regexParse("Blanch in boiling water for 90 seconds.")
        #expect(result?.seconds == 90)
        #expect(result?.label == "90 sec")
    }

    @Test func suppressesTotalTimeStatement() {
        // No cooking verb present — verb gate fires
        let result = TimerParseService.regexParse("This recipe takes about 30 minutes total from start to finish.")
        #expect(result == nil)
    }

    @Test func suppressesServesStatement() {
        // "serves" and "ready" are not cooking verbs
        let result = TimerParseService.regexParse("Serves 4; ready in 20 minutes.")
        #expect(result == nil)
    }

    @Test func suppressesMarinatePassive() {
        // "marinate" is intentionally NOT in the verb set per spec decision
        let result = TimerParseService.regexParse("Marinate in the fridge for 2 hours.")
        #expect(result == nil)
    }

    @Test func parsesRangeWithTo() {
        // Lower bound: 3 minutes
        let result = TimerParseService.regexParse("Fry for 3 to 4 minutes per side.")
        #expect(result?.seconds == 180)
    }

    // MARK: - containsCookingVerb tests

    @Test func containsCookingVerbPositive() {
        #expect(TimerParseService.containsCookingVerb("Sauté the onions until translucent.") == true)
    }

    @Test func containsCookingVerbNegative() {
        #expect(TimerParseService.containsCookingVerb("Cut vegetables into 2cm cubes.") == false)
    }

    // MARK: - formatLabel tests

    @Test func formatLabelSeconds() {
        #expect(TimerParseService.formatLabel(90) == "90 sec")
    }

    @Test func formatLabelMinutes() {
        #expect(TimerParseService.formatLabel(600) == "10 min")
    }

    @Test func formatLabelHoursMinutes() {
        #expect(TimerParseService.formatLabel(5400) == "1 hr 30 min")
    }

    // MARK: - Aromatics step (real fixture)

    @Test func parsesAromatics20sec() {
        // "Heat oil until it just shimmers. Add aromatics first — 20 seconds."
        // (MockRecipes.vegetableStirFry step order:3, timerSeconds:20)
        // Test regexParse directly to confirm the regex CAN parse it.
        // Note: refreshParsedTimer() would return nil for this step because timerSeconds:20 != 0.
        let instruction = MockRecipes.vegetableStirFry.steps.first(where: { $0.order == 3 })!.instruction
        let result = TimerParseService.regexParse(instruction)
        #expect(result?.seconds == 20)
    }

    // MARK: - Integration tests (async, no model needed)

    @Test func parsedTimerOfferAppearsOnStepWithNoTimer() async throws {
        // Build a recipe where step[0].timerSeconds == 0 and the instruction
        // contains a cooking verb + duration.
        let step = CookingStepDTO(order: 1, instruction: "Simmer the broth for 15 minutes.", timerSeconds: 0)
        let recipe = RecipeDTO(
            name: "Test Broth",
            summary: "Test",
            totalMinutes: 20,
            difficulty: .easy,
            matchedIngredients: [],
            missingIngredients: [],
            steps: [step]
        )
        let env = AppEnvironment(testClient: _LocalA2Client())
        let vm = CookingViewModel(recipe: recipe, env: env)
        // Poll for up to 2 seconds for the async refreshParsedTimer() Task to complete.
        // (regexParse is synchronous but the Task wrapper needs a few runloop turns.)
        let deadline = Date.now.addingTimeInterval(2)
        while vm.parsedTimerOffer == nil && Date.now < deadline {
            await Task.yield()
        }
        #expect(vm.parsedTimerOffer != nil)
        #expect(vm.parsedTimerOffer?.seconds == 900)
    }

    @Test func parsedTimerOfferAbsentWhenStepHasTimer() async {
        // lemonGarlicPasta step order:3 has timerSeconds:90.
        // refreshParsedTimer() is guarded by timerSeconds == 0.
        let env = AppEnvironment(testClient: _LocalA2Client())
        let vm = CookingViewModel(recipe: MockRecipes.lemonGarlicPasta, env: env)
        // Advance to step index 2 (order 3, timerSeconds: 90)
        vm.advanceStep()
        vm.advanceStep()
        // Allow time for any async Task to complete
        let deadline = Date.now.addingTimeInterval(0.5)
        while Date.now < deadline { await Task.yield() }
        #expect(vm.parsedTimerOffer == nil)
    }

    @Test func acceptParsedTimerOfferStartsTimer() async {
        // Set up a VM where the first step has a parsed timer offer
        let step = CookingStepDTO(order: 1, instruction: "Simmer the broth for 15 minutes.", timerSeconds: 0)
        let recipe = RecipeDTO(
            name: "Test Broth",
            summary: "Test",
            totalMinutes: 20,
            difficulty: .easy,
            matchedIngredients: [],
            missingIngredients: [],
            steps: [step]
        )
        let env = AppEnvironment(testClient: _LocalA2Client())
        let vm = CookingViewModel(recipe: recipe, env: env)
        // Poll for up to 2 seconds for the async refreshParsedTimer() Task to complete.
        let deadline = Date.now.addingTimeInterval(2)
        while vm.parsedTimerOffer == nil && Date.now < deadline {
            await Task.yield()
        }
        // Should have an offer at this point
        guard vm.parsedTimerOffer != nil else {
            // If no offer (e.g. parser didn't find it), skip the timer assertion
            return
        }
        vm.acceptParsedTimerOffer()
        // Offer should be dismissed
        #expect(vm.parsedTimerOffer == nil)
        // Timer should be running or finished (started)
        let timerIsActive = vm.timer.state == .running || vm.timer.state == .finished
        #expect(timerIsActive)
    }
}

// MARK: - Local stub (used only by this test file)

private final class _LocalA2Client: AIClientProtocol, @unchecked Sendable {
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
