import Foundation

/// Centralised assembly for all Gemini prompt fragments.
/// All methods are pure (no I/O, no stored state) so they are trivially testable.
/// Call sites in GeminiClient compose these into system-instruction strings.
enum PromptBuilder {

    // MARK: - Schema / rules fragments (shared across recipe-gen methods)

    /// The canonical step-schema JSON example, inlined into the system prompt.
    /// Contains timerSeconds and requiresPhotoCheck — tested by PromptBuilderTests.
    /// Use for ingredient-mode (suggestRecipes): matchedIngredients and missingIngredients
    /// reflect the user's pantry split.
    static func stepSchemaJSON() -> String {
        return """
        {
          "ingredients": ["onion", "tomato"],
          "recipes": [
            {
              "name": "Tomato Pasta",
              "description": "A quick weeknight pasta",
              "totalMinutes": 25,
              "difficulty": "easy",
              "matchedIngredients": ["onion", "tomato"],
              "missingIngredients": ["pasta", "olive oil"],
              "steps": [
                {"order": 1, "instruction": "Bring a pot of salted water to a boil.", "label": "Boil water", "timerSeconds": 0, "requiresPhotoCheck": false, "donenessIndicators": null},
                {"order": 2, "instruction": "Cook pasta until al dente.", "label": "Cook pasta", "timerSeconds": 540, "requiresPhotoCheck": true, "donenessIndicators": "Slightly firm to the bite."}
              ]
            }
          ]
        }
        """
    }

    /// Dish-mode step-schema JSON example, inlined into the suggestRecipesForDish system prompt.
    /// The user has NOT shared their pantry, so matchedIngredients is always empty and
    /// missingIngredients lists everything needed. This example is a stronger signal than
    /// the prose rule — using the ingredient-mode example here would cause the model to
    /// populate matchedIngredients incorrectly for dish-mode results.
    static func stepSchemaJSONForDish() -> String {
        return """
        {
          "recipes": [
            {
              "name": "Classic Carbonara",
              "description": "Roman-style with guanciale, pecorino, and egg",
              "totalMinutes": 25,
              "difficulty": "medium",
              "ingredients": [],
              "matchedIngredients": [],
              "missingIngredients": ["spaghetti", "guanciale", "pecorino", "egg yolks"],
              "steps": [
                {"order": 1, "instruction": "Bring a pot of salted water to a boil.", "label": "Boil water", "timerSeconds": 0, "requiresPhotoCheck": false, "donenessIndicators": null},
                {"order": 2, "instruction": "Cook spaghetti until al dente.", "label": "Cook pasta", "timerSeconds": 540, "requiresPhotoCheck": true, "donenessIndicators": "Slightly firm to the bite."}
              ]
            }
          ]
        }
        """
    }

    /// The recipe rules block ("5 to 8 steps...", "Use timerSeconds > 0...").
    /// Caller is responsible for trailing newline if needed.
    static func recipeRulesBlock() -> String {
        return """
        Rules:
        - 5 to 8 steps per recipe.
        - Use `timerSeconds > 0` for waiting steps (boil, simmer, bake, rest). Use 0 for prep.
        - Set `requiresPhotoCheck: true` only for steps where visual doneness matters (searing, baking, frying).
        - Difficulty is "easy", "medium", or "hard".
        - Step instructions: one or two short sentences (~120 chars), warm and direct.
        """
    }

    // MARK: - Contextual clauses (from injected services / PromptContext)

    /// Equipment clause from EquipmentPreferences, or "" if no equipment set.
    static func equipmentClause() -> String {
        return EquipmentPreferences.currentPromptDescription().map {
            "The user can cook with: \($0). Do NOT suggest recipes that require equipment they don't have."
        } ?? ""
    }

    /// Taste/pantry/planning clauses from a PromptContext. Each returns "" when nil
    /// so callers can join without guarding.
    static func tasteClause(_ ctx: PromptContext) -> String {
        return ctx.tasteClause.map { "\($0) " } ?? ""
    }

    static func pantryClause(_ ctx: PromptContext) -> String {
        return ctx.pantryClause.map { "\($0) " } ?? ""
    }

    static func planningClause(_ ctx: PromptContext) -> String {
        return ctx.planningClause.map { "\($0) " } ?? ""
    }

    /// Epicure grounding clause from the injected grounding service.
    /// When the service returns "", this also returns "" so callers can interpolate safely.
    static func epicureGroundingClause(for ingredients: [String], grounding: EpicureGrounding) -> String {
        return grounding.facts(forIngredients: ingredients)
    }

    static func epicureGroundingClauseForDish(_ dish: String, grounding: EpicureGrounding) -> String {
        return grounding.facts(forDish: dish)
    }
}
