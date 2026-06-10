import Testing
import Foundation
import SwiftData
@testable import coockery_app

/// On-disk migration tests.
/// Lightweight migration runs against a real SQLite file — in-memory tests can pass
/// while the actual device migration fails. These tests create a V1 fixture store,
/// run migration through CokkeryMigrationPlan, and assert every record survives.
@Suite("MigrationTests")
@MainActor
struct MigrationTests {

    @Test func v1StoreOpensThroughMigrationPlanWithNoDataLoss() async throws {
        // 1. Create a temp file URL for the V1 store.
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".store")
        defer {
            // Clean up temp store + siblings
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(
                    at: URL(fileURLWithPath: tmpURL.path + suffix))
            }
        }

        // 2. Build a V1 ModelContainer pointing at that file, insert fixture data.
        let v1Schema = Schema(versionedSchema: CokkerySchemaV1.self)
        let v1Config = ModelConfiguration(schema: v1Schema, url: tmpURL)
        let v1Container = try ModelContainer(for: v1Schema, configurations: [v1Config])
        let v1Context = v1Container.mainContext

        // Insert a V1.Recipe with a step
        let recipe = CokkerySchemaV1.Recipe()
        recipe.id = UUID()
        recipe.name = "Test Pasta"
        recipe.summary = "A simple pasta dish"
        recipe.totalMinutes = 20
        recipe.difficultyRaw = "easy"
        recipe.heroImageURL = URL(string: "https://example.com/pasta.jpg")
        recipe.matchedIngredients = ["pasta", "tomato"]
        recipe.missingIngredients = ["basil"]
        recipe.isSaved = true
        recipe.createdAt = Date(timeIntervalSinceReferenceDate: 0)

        let step = CokkerySchemaV1.CookingStep()
        step.id = UUID()
        step.order = 0
        step.instruction = "Boil the pasta"
        step.timerSeconds = 600
        recipe.steps = [step]
        v1Context.insert(recipe)

        // Insert a V1.CookingSession with chatHistory
        let session = CokkerySchemaV1.CookingSession()
        session.id = UUID()
        session.recipeID = recipe.id
        session.recipeName = "Test Pasta"
        session.currentStepIndex = 1
        session.isComplete = false

        let chatMsg = CokkerySchemaV1.ChatMessage()
        chatMsg.id = UUID()
        chatMsg.roleRaw = "user"
        chatMsg.content = "Is the pasta done?"
        session.chatHistory = [chatMsg]
        v1Context.insert(session)

        // Insert a V1.Ingredient
        let ingredient = CokkerySchemaV1.Ingredient()
        ingredient.id = UUID()
        ingredient.name = "pasta"
        ingredient.confidence = 0.9
        v1Context.insert(ingredient)

        try v1Context.save()

        // Force all pending changes to flush to disk before migration
        v1Context.processPendingChanges()

        // Release V1 container (important: migration requires the store be closed)
        // We can't explicitly close, but creating a new container on the same URL
        // from a different schema signals the migration.

        // 3. Re-open the same file with the V2 schema through the migration plan.
        let v2Schema = Schema(versionedSchema: CokkerySchemaV2.self)
        let v2Config = ModelConfiguration(schema: v2Schema, url: tmpURL)
        let v2Container = try ModelContainer(
            for: v2Schema,
            migrationPlan: CokkeryMigrationPlan.self,
            configurations: [v2Config]
        )
        let v2Context = v2Container.mainContext

        // 4. Assert the Recipe survives with name and steps intact.
        let recipeFetch = FetchDescriptor<Recipe>()
        let recipes = try v2Context.fetch(recipeFetch)
        #expect(recipes.count == 1, "Recipe count should be 1 after migration")

        let migratedRecipe = try #require(recipes.first)
        #expect(migratedRecipe.name == "Test Pasta", "Recipe name must survive migration")
        #expect(migratedRecipe.totalMinutes == 20, "Recipe totalMinutes must survive")
        #expect(migratedRecipe.isSaved == true, "Recipe isSaved must survive")
        #expect(migratedRecipe.matchedIngredients == ["pasta", "tomato"],
                "matchedIngredients must survive migration")
        #expect(migratedRecipe.steps.count == 1, "Recipe steps must survive migration")
        #expect(migratedRecipe.steps.first?.instruction == "Boil the pasta",
                "Step instruction must survive migration")

        // 5. Assert the CookingSession survives.
        let sessionFetch = FetchDescriptor<CookingSession>()
        let sessions = try v2Context.fetch(sessionFetch)
        #expect(sessions.count == 1, "CookingSession count should be 1 after migration")
        let migratedSession = try #require(sessions.first)
        #expect(migratedSession.recipeName == "Test Pasta",
                "CookingSession recipeName must survive migration")
        #expect(migratedSession.currentStepIndex == 1,
                "CookingSession currentStepIndex must survive migration")

        // 6. Verify no crash occurs when opening — Ingredient and ChatMessage are
        //    simply absent from V2 (their types are not queried).
    }
}
