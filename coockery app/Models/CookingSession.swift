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
    // chatHistory relationship removed in V2 schema migration (ChatMessage @Model dropped)

    /// 1–5 cook rating. nil = not yet rated. Set at the CompletionView moment.
    var rating: Int?

    /// Optional cook notes entered at CompletionView or edited later from HistoryView detail.
    /// User-supplied text; must pass through StringSanitizer before any prompt injection.
    var notes: String?

    /// Compact JSON blob of the last 50 in-cooking chat messages for this session.
    /// Encoded as [StoredChatMessage] via JSONEncoder. nil = no chat in this session.
    /// Must pass through StringSanitizer if user text is re-injected into prompts.
    var chatTranscriptData: Data?

    init(
        id: UUID = UUID(),
        recipeID: UUID,
        recipeName: String,
        startedAt: Date = .now,
        endedAt: Date? = nil,
        currentStepIndex: Int = 0,
        isComplete: Bool = false,
        rating: Int? = nil,
        notes: String? = nil,
        chatTranscriptData: Data? = nil
    ) {
        self.id = id
        self.recipeID = recipeID
        self.recipeName = recipeName
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.currentStepIndex = currentStepIndex
        self.isComplete = isComplete
        self.rating = rating
        self.notes = notes
        self.chatTranscriptData = chatTranscriptData
    }

    /// Computed-only status — no stored field, no migration.
    /// Write path (WP9): stale sessions are abandoned by setting `endedAt = .now` while
    /// leaving `isComplete = false`, making `.abandoned` reachable.
    enum Status { case inProgress, abandoned, done }
    var status: Status {
        if isComplete { return .done }
        if endedAt != nil { return .abandoned }
        return .inProgress
    }
}
