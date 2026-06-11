import Foundation
import SwiftData

/// V4 schema — activates Track C (Living Pantry, rank 13, 2026-06-10).
/// Adds: PantryItem (manual pantry inventory with shelf-life tracking).
/// Frozen as nested copies for V5 (H4 chat persistence, rank 24, Phase 5 hardening).
/// These nested @Model classes must hash-match the on-disk V4 store.
/// Do NOT edit after V5 ships — changes invalidate the migration checksum.
enum CokkerySchemaV4: VersionedSchema {
    static var versionIdentifier = Schema.Version(4, 0, 0)
    static var models: [any PersistentModel.Type] {
        [CokkerySchemaV4.Recipe.self,
         CokkerySchemaV4.CookingStep.self,
         CokkerySchemaV4.CookingSession.self,
         CokkerySchemaV4.PantryItem.self]
    }

    // MARK: - Frozen V4 nested copies

    @Model final class Recipe {
        var id: UUID
        var name: String
        var summary: String
        var totalMinutes: Int
        var difficultyRaw: String
        @Attribute(.externalStorage) var heroImageData: Data?
        var matchedIngredients: [String]
        var missingIngredients: [String]
        @Relationship(deleteRule: .cascade) var steps: [CookingStep]
        var isSaved: Bool
        var createdAt: Date
        var scalingFactor: Double = 1.0

        init() {
            self.id = UUID()
            self.name = ""
            self.summary = ""
            self.totalMinutes = 0
            self.difficultyRaw = "easy"
            self.heroImageData = nil
            self.matchedIngredients = []
            self.missingIngredients = []
            self.steps = []
            self.isSaved = false
            self.createdAt = Date()
            self.scalingFactor = 1.0
        }
    }

    @Model final class CookingStep {
        var id: UUID
        var order: Int
        var instruction: String
        var label: String?
        var timerSeconds: Int
        var requiresPhotoCheck: Bool
        var donenessIndicators: String?

        init() {
            self.id = UUID()
            self.order = 0
            self.instruction = ""
            self.label = nil
            self.timerSeconds = 0
            self.requiresPhotoCheck = false
            self.donenessIndicators = nil
        }
    }

    @Model final class CookingSession {
        var id: UUID
        var recipeID: UUID
        var recipeName: String
        var startedAt: Date
        var endedAt: Date?
        var currentStepIndex: Int
        var isComplete: Bool
        var rating: Int?
        var notes: String?
        // chatTranscriptData NOT present in V4 — added in V5 (H4)

        init() {
            self.id = UUID()
            self.recipeID = UUID()
            self.recipeName = ""
            self.startedAt = Date()
            self.endedAt = nil
            self.currentStepIndex = 0
            self.isComplete = false
            self.rating = nil
            self.notes = nil
        }
    }

    @Model final class PantryItem {
        var id: UUID
        var name: String
        var categoryRaw: String
        var addedAt: Date
        var estimatedShelfLifeDays: Int?
        var quantity: String?
        var sourceRaw: String
        var restockRequested: Bool
        var isDepleted: Bool
        var depletedAt: Date?

        init() {
            self.id = UUID()
            self.name = ""
            self.categoryRaw = "other"
            self.addedAt = Date()
            self.estimatedShelfLifeDays = nil
            self.quantity = nil
            self.sourceRaw = "manual"
            self.restockRequested = false
            self.isDepleted = false
            self.depletedAt = nil
        }
    }
}
