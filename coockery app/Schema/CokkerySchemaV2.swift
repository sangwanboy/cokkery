import Foundation
import SwiftData

/// V2 schema — frozen copies of the live model shapes at V2 ship time (WP6, 2026-06-10).
/// Drops: Ingredient, ChatMessage, CookingSession.chatHistory, Recipe.heroImageURL.
/// Adds: Recipe.heroImageData (externalStorage).
///
/// These nested @Model classes must hash-match the on-disk SQLite store written by the
/// V2 binary. Do NOT edit after shipping V3 — changes invalidate the migration checksum.
///
/// Track B (rank 10) activates V3 (CookingSession.rating:Int?, notes:String?; Recipe.scalingFactor:Double=1.0)
/// by adding CokkerySchemaV3 (references live top-level classes) to CokkeryMigrationPlan.
/// Track C (rank 13) does the same for CokkerySchemaV4 (+ PantryItem).
enum CokkerySchemaV2: VersionedSchema {
    static var versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self]
    }

    @Model final class Recipe {
        var id: UUID
        var name: String
        var summary: String
        var totalMinutes: Int
        var difficultyRaw: String
        // heroImageURL dropped from V2 (was present in V1)
        @Attribute(.externalStorage) var heroImageData: Data?
        var matchedIngredients: [String]
        var missingIngredients: [String]
        @Relationship(deleteRule: .cascade) var steps: [CookingStep]
        var isSaved: Bool
        var createdAt: Date
        // scalingFactor NOT present in V2 — added in V3 (B1)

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
        // chatHistory dropped from V2 (was present in V1)
        // rating, notes NOT present in V2 — added in V3 (B1)

        init() {
            self.id = UUID()
            self.recipeID = UUID()
            self.recipeName = ""
            self.startedAt = Date()
            self.endedAt = nil
            self.currentStepIndex = 0
            self.isComplete = false
        }
    }
}

/// V3 schema — frozen copies of the live model shapes at V3 ship time (B1, 2026-06-10).
/// Adds: CookingSession.rating:Int?, CookingSession.notes:String?, Recipe.scalingFactor:Double.
/// Do NOT edit after V4 ships — changes invalidate the migration checksum.
/// V4 is activated by C1 (Track C, rank 13): + PantryItem.
enum CokkerySchemaV3: VersionedSchema {
    static var versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        [CokkerySchemaV3.Recipe.self, CokkerySchemaV3.CookingStep.self, CokkerySchemaV3.CookingSession.self]
    }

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
        var scalingFactor: Double = 1.0   // added in V3; default required for lightweight migration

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
        var rating: Int?       // added in V3
        var notes: String?     // added in V3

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
}

// enum CokkerySchemaV4: VersionedSchema { ... }   // C1 fills this below (in CokkerySchemaV4.swift)
