import Testing
import Foundation
import SwiftData
@testable import coockery_app

@Suite("TasteProfileServiceTests")
@MainActor
struct TasteProfileServiceTests {

    // MARK: Helpers

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: CokkerySchemaV3.self),
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeSession(recipeID: UUID, rating: Int?, complete: Bool = true) -> CookingSession {
        CookingSession(recipeID: recipeID, recipeName: "Test", isComplete: complete, rating: rating)
    }

    private func makeRecipe(ingredients: [String], minutes: Int = 25) -> Recipe {
        Recipe(name: "Test", summary: "", totalMinutes: minutes, difficulty: .easy,
               matchedIngredients: ingredients, missingIngredients: [])
    }

    // MARK: Gate tests

    @Test func belowGateReturnsNil() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        // Only 2 rated sessions — below the 3-cook gate
        let r1 = makeRecipe(ingredients: ["tomato", "basil"])
        let r2 = makeRecipe(ingredients: ["garlic", "olive oil"])
        ctx.insert(r1); ctx.insert(r2)
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 4)
        ctx.insert(s1); ctx.insert(s2)
        let sessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let recipes = (try? ctx.fetch(FetchDescriptor<Recipe>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
        let clause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        #expect(clause == nil, "Should return nil with fewer than \(TasteProfileService.minimumRatedCooks) rated cooks")
    }

    @Test func atGateReturnsNonNilClause() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        // Exactly 3 rated sessions with Mediterranean-leaning ingredients
        let r1 = makeRecipe(ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(ingredients: ["olive oil", "tomato", "onion"])
        let r3 = makeRecipe(ingredients: ["garlic", "lemon", "parsley"])
        [r1, r2, r3].forEach { ctx.insert($0) }
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 4)
        let s3 = makeSession(recipeID: r3.id, rating: 3)
        [s1, s2, s3].forEach { ctx.insert($0) }
        let sessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let recipes = (try? ctx.fetch(FetchDescriptor<Recipe>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
        let clause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        #expect(clause != nil, "Should return a clause with exactly 3 rated cooks")
    }

    @Test func clauseRespects60TokenBudget() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        // 5 sessions — generate a clause and verify word count
        let ingredients = [["tomato","basil","garlic"], ["olive oil","onion","pepper"],
                           ["chicken","lemon","herbs"], ["pasta","cream","mushroom"], ["beef","carrot","potato"]]
        let sessions = ingredients.enumerated().map { i, names -> CookingSession in
            let r = makeRecipe(ingredients: names, minutes: 20 + i * 5)
            ctx.insert(r)
            let s = makeSession(recipeID: r.id, rating: (i % 5) + 1)
            ctx.insert(s)
            return s
        }
        _ = sessions // suppress unused warning
        let allSessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let allRecipes = (try? ctx.fetch(FetchDescriptor<Recipe>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: allRecipes.map { ($0.id, $0) })
        if let clause = TasteProfileService.shared.tasteClause(sessions: allSessions, recipesByID: byID) {
            let words = clause.split(separator: " ").count
            #expect(words <= TasteProfileService.maxWords,
                    "Clause '\(clause)' exceeds \(TasteProfileService.maxWords) words (\(words))")
        }
    }

    @Test func unratedSessionsIgnored() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        // 5 sessions but only 2 are rated — below gate even though 5 exist
        let r = makeRecipe(ingredients: ["tomato", "basil"])
        ctx.insert(r)
        for i in 0..<5 {
            let s = makeSession(recipeID: r.id, rating: i < 2 ? (i + 3) : nil)
            ctx.insert(s)
        }
        let sessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let byID: [UUID: Recipe] = [r.id: r]
        let clause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        #expect(clause == nil, "Unrated sessions must not count toward the gate")
    }

    @Test func incompleteSessionsIgnored() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        let r = makeRecipe(ingredients: ["tomato", "basil", "garlic"])
        ctx.insert(r)
        // 3 rated but incomplete sessions (abandoned cooks)
        for _ in 0..<3 {
            let s = makeSession(recipeID: r.id, rating: 5, complete: false)
            ctx.insert(s)
        }
        let sessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let byID: [UUID: Recipe] = [r.id: r]
        let clause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        #expect(clause == nil, "Incomplete (abandoned) sessions must not count toward the gate")
    }
}
