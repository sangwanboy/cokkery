import Foundation

/// Contextual clauses injected into Gemini recipe-suggestion prompts.
/// All fields are optional — callers set only what they have.
/// All String values must already be StringSanitizer-cleaned by the caller
/// before being placed into PromptContext. PromptContext is a plain data carrier,
/// not a sanitization layer.
struct PromptContext {
    /// Taste profile clause from TasteProfileService (B2). ≤3 sentences, ≤45 words.
    var tasteClause: String?
    /// Pantry clause from PantryService (C3). Lists non-depleted items, use-soon prefix.
    var pantryClause: String?
    /// Planning clause (D2): one sentence noting today's or tomorrow's planned dinner,
    /// sanitized via StringSanitizer. Injected into suggestRecipes so the suggestion
    /// list can gently vary from tonight's plan. Small, optional, ≤20 words.
    /// Example: "The user has already planned Chicken Tikka Masala for tonight."
    var planningClause: String?

    static let empty = PromptContext()
}
