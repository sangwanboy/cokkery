import Foundation
import SwiftData

/// V1 schema — frozen copies of the live model shapes at app launch.
/// These nested @Model classes must hash-match the on-disk SQLite store written by the
/// v1 binary; any attribute option or delete-rule divergence breaks version detection
/// and silently wipes the device. Do NOT edit these after shipping v2.
enum CokkerySchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self, ChatMessage.self, Ingredient.self]
    }

    @Model final class Recipe {
        var id: UUID
        var name: String
        var summary: String
        var totalMinutes: Int
        var difficultyRaw: String
        var heroImageURL: URL?                                   // present in V1, dropped in V2
        @Attribute(.externalStorage) var heroImageData: Data?
        var matchedIngredients: [String]
        var missingIngredients: [String]
        @Relationship(deleteRule: .cascade) var steps: [CookingStep]
        var isSaved: Bool
        var createdAt: Date

        init() {
            self.id = UUID()
            self.name = ""
            self.summary = ""
            self.totalMinutes = 0
            self.difficultyRaw = "easy"
            self.heroImageURL = nil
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
        @Relationship(deleteRule: .cascade) var chatHistory: [ChatMessage]   // dropped in V2

        init() {
            self.id = UUID()
            self.recipeID = UUID()
            self.recipeName = ""
            self.startedAt = Date()
            self.endedAt = nil
            self.currentStepIndex = 0
            self.isComplete = false
            self.chatHistory = []
        }
    }

    @Model final class ChatMessage {
        var id: UUID
        var roleRaw: String
        var content: String
        var timestamp: Date
        var attachedImageData: Data?

        init() {
            self.id = UUID()
            self.roleRaw = "user"
            self.content = ""
            self.timestamp = Date()
            self.attachedImageData = nil
        }
    }

    @Model final class Ingredient {
        var id: UUID
        var name: String
        var confidence: Double

        init() {
            self.id = UUID()
            self.name = ""
            self.confidence = 1.0
        }
    }
}
