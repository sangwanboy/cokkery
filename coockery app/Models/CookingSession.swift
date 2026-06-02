import Foundation
import SwiftData

@Model
final class CookingSession {
    var id: UUID
    var recipeID: UUID
    var recipeName: String
    var startedAt: Date
    var endedAt: Date?
    var currentStepIndex: Int
    var isComplete: Bool
    @Relationship(deleteRule: .cascade) var chatHistory: [ChatMessage]

    init(
        id: UUID = UUID(),
        recipeID: UUID,
        recipeName: String,
        startedAt: Date = .now,
        endedAt: Date? = nil,
        currentStepIndex: Int = 0,
        isComplete: Bool = false,
        chatHistory: [ChatMessage] = []
    ) {
        self.id = id
        self.recipeID = recipeID
        self.recipeName = recipeName
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.currentStepIndex = currentStepIndex
        self.isComplete = isComplete
        self.chatHistory = chatHistory
    }
}
