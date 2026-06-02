import Foundation

/// Generic cooking-assistant client. Mock and live (Gemini) implementations both conform.
/// The legacy name `ClaudeAPIClientProtocol` is kept as a typealias to avoid touching call sites
/// during the Gemini migration; new code should reference `AIClientProtocol`.
protocol AIClientProtocol {
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO]
    func suggestRecipes(ingredients: [IngredientDTO]) async throws -> [RecipeDTO]
    func suggestRecipesForDish(_ dishName: String) async throws -> [RecipeDTO]
    func checkDoneness(imageData: Data, step: CookingStepDTO, recipeName: String) async throws -> DonenessResult
    func chatStream(messages: [ChatTurn], recipeName: String, step: CookingStepDTO, totalSteps: Int) -> AsyncThrowingStream<String, Error>

    /// Conversational recipe discovery. Returns a text reply plus an optional fresh batch
    /// of recipe cards. The model returns recipes when the user asks for a dish, a
    /// variation, or a refinement; returns an empty `recipes` array for off-topic / Q&A
    /// turns ("what's a roux?", "is sesame oil different from chili oil?").
    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply

    /// Optional: generate a photorealistic hero image of the finished dish.
    /// Returns the raw image bytes (PNG or JPEG). Implementations that don't support image gen
    /// should throw `ClaudeAPIError.parsing("image generation not supported")` or similar.
    func generateDishImage(recipe: RecipeDTO) async throws -> Data
}

// Back-compat alias so existing call sites referring to ClaudeAPIClientProtocol still compile.
typealias ClaudeAPIClientProtocol = AIClientProtocol

struct ChatTurn: Hashable {
    let role: ChatRole
    let content: String
    /// Optional photo the user attached to this turn (JPEG bytes). Only meaningful on the
    /// latest user message — the Gemini chat call doesn't re-send earlier images on each
    /// turn (cost and context-window reasons).
    var imageJPEG: Data? = nil
}

/// Persistent anchor for every `recipeChat` turn — the model sees this every call so the
/// original opener never drifts away when history is windowed.
struct RecipeChatContext {
    /// Set on the dish-text entry path. Mutually exclusive with `ingredients`.
    var dish: String?
    /// Set on the photo-ingredients entry path (verified list). May be empty for the
    /// open-ended "chat with the chef" entry.
    var ingredients: [IngredientDTO]

    static let openEnded = RecipeChatContext(dish: nil, ingredients: [])

    static func forDish(_ name: String) -> RecipeChatContext {
        RecipeChatContext(dish: name, ingredients: [])
    }

    static func forIngredients(_ ingredients: [IngredientDTO]) -> RecipeChatContext {
        RecipeChatContext(dish: nil, ingredients: ingredients)
    }
}

/// Envelope returned by `recipeChat`. An empty `recipes` array is the signal that the
/// agent answered conversationally without proposing new dishes.
struct RecipeChatReply {
    let reply: String
    let recipes: [RecipeDTO]
}

enum ClaudeAPIError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case httpError(status: Int, body: String)
    case parsing(String)
    case network(Error)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "Add your service-account credentials in Profile to use the AI assistant."
        case .invalidResponse: return "I couldn't understand the AI response. Try again."
        case .httpError(let status, _): return "Server returned \(status)."
        case .parsing(let detail): return "Couldn't parse the AI response — \(detail)"
        case .network(let err): return err.localizedDescription
        }
    }
}
