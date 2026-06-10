import Foundation
import Testing
import SwiftData
@testable import coockery_app

@Suite("HistorySearchTests")
@MainActor
struct HistorySearchTests {

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: CokkerySchemaV3.self),
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func searchByRecipeNameMatchesSubstring() throws {
        let sessions: [CookingSession] = [
            CookingSession(recipeID: UUID(), recipeName: "Lemon Garlic Pasta", isComplete: true),
            CookingSession(recipeID: UUID(), recipeName: "Mushroom Omelette", isComplete: true),
            CookingSession(recipeID: UUID(), recipeName: "Vegetable Stir Fry", isComplete: true),
        ]
        let q = "lemon"
        let filtered = sessions.filter { $0.recipeName.lowercased().contains(q) }
        #expect(filtered.count == 1)
        #expect(filtered.first?.recipeName == "Lemon Garlic Pasta")
    }

    @Test func searchByNotesMatchesSubstring() throws {
        let s1 = CookingSession(recipeID: UUID(), recipeName: "Pasta", isComplete: true, notes: "Added chili flakes")
        let s2 = CookingSession(recipeID: UUID(), recipeName: "Soup", isComplete: true, notes: nil)
        let sessions = [s1, s2]
        let q = "chili"
        let filtered = sessions.filter {
            $0.recipeName.lowercased().contains(q) || ($0.notes?.lowercased().contains(q) ?? false)
        }
        #expect(filtered.count == 1)
        #expect(filtered.first?.notes == "Added chili flakes")
    }

    @Test func emptySearchTermReturnsAll() throws {
        let sessions: [CookingSession] = [
            CookingSession(recipeID: UUID(), recipeName: "A", isComplete: true),
            CookingSession(recipeID: UUID(), recipeName: "B", isComplete: true),
        ]
        let q = ""
        let filtered = q.trimmingCharacters(in: .whitespaces).isEmpty ? sessions : sessions.filter {
            $0.recipeName.lowercased().contains(q)
        }
        #expect(filtered.count == 2)
    }

    @Test func whitespaceOnlySearchReturnsAll() throws {
        let sessions: [CookingSession] = [
            CookingSession(recipeID: UUID(), recipeName: "Soup", isComplete: true),
        ]
        let q = "   "
        let filtered = q.trimmingCharacters(in: .whitespaces).isEmpty ? sessions : sessions.filter {
            $0.recipeName.lowercased().contains(q)
        }
        #expect(filtered.count == 1)
    }

    @Test func searchByIngredientMatchesViaRecipeByIDJoin() throws {
        // Simulate the filteredSessions logic using a recipeByID dict join
        let recipeID = UUID()
        let recipe = Recipe(
            id: recipeID,
            name: "Garlic Bread",
            summary: "",
            totalMinutes: 10,
            matchedIngredients: ["garlic", "butter"],
            missingIngredients: ["baguette"]
        )
        let session = CookingSession(recipeID: recipeID, recipeName: "Garlic Bread", isComplete: true)
        let recipeByID: [UUID: Recipe] = [recipeID: recipe]
        let sessions = [session]
        let q = "baguette"
        let filtered = sessions.filter { s in
            s.recipeName.lowercased().contains(q)
            || (s.notes?.lowercased().contains(q) ?? false)
            || (recipeByID[s.recipeID].map { r in
                r.matchedIngredients.contains { $0.lowercased().contains(q) }
                || r.missingIngredients.contains { $0.lowercased().contains(q) }
            } ?? false)
        }
        #expect(filtered.count == 1, "Should match via missingIngredients")
    }
}
