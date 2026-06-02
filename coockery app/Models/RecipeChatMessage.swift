import Foundation
import Observation

/// One message in a recipe-discovery chat. Reference-type because `recipes` contains
/// `@Observable RecipeDisplay` values whose `imageData` gets filled in asynchronously
/// after the message is rendered.
@MainActor
@Observable
final class RecipeChatMessage: Identifiable {
    let id: UUID
    let role: ChatRole
    var text: String
    /// Recipe cards rendered below the text bubble. Empty for plain-text turns and
    /// for error / opener rows.
    var recipes: [RecipeDisplay]
    /// Photo the user attached to this turn (JPEG bytes). Rendered as a thumbnail above
    /// the text bubble and sent to Gemini with the prompt. Only meaningful on user turns.
    var imageJPEG: Data?
    let timestamp: Date
    /// True for the synthetic welcome bubble shown on the open-ended chat entry. Excluded
    /// from the history sent to Gemini so the model isn't anchored to a UI-chrome string.
    let isOpener: Bool
    /// True for assistant rows that represent a failed Gemini call. Renders as a red bubble
    /// with a "Retry" pill that re-sends the last user turn.
    let isError: Bool

    init(
        id: UUID = UUID(),
        role: ChatRole,
        text: String,
        recipes: [RecipeDisplay] = [],
        imageJPEG: Data? = nil,
        timestamp: Date = .now,
        isOpener: Bool = false,
        isError: Bool = false
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.recipes = recipes
        self.imageJPEG = imageJPEG
        self.timestamp = timestamp
        self.isOpener = isOpener
        self.isError = isError
    }
}
