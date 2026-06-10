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
    // Track D: var weekPlanningClause: String?   — reserved, not yet used

    static let empty = PromptContext()
}
