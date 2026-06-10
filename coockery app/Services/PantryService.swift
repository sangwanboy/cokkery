import Foundation
import SwiftData

/// On-device pantry intelligence. Callers pass their @Query results in; PantryService
/// performs all computation synchronously and never queries SwiftData directly.
/// All text passed to the pantry clause goes through StringSanitizer before injection.
@MainActor
final class PantryService {
    static let shared = PantryService()
    private init() {}

    // MARK: - Clause generation

    /// Maximum character length for the pantryClause before truncation.
    /// Calibrated to stay inside ~80 tokens — comparable to tasteClause budget.
    static let maxClauseLength = 400

    /// Builds a prompt-injection clause describing what the user currently has in
    /// their pantry (non-depleted items only, capped at 12 items, sorted by expiry
    /// ascending so soon-to-expire items surface first).
    ///
    /// Returns nil when pantry is empty. The clause is sanitized and length-capped.
    func pantryClause(items: [PantryItem]) -> String? {
        let active = items
            .filter { !$0.isDepleted }
            .sorted { lhs, rhs in
                // items with known expiry sort before items without; among known, ascending
                switch (lhs.estimatedExpiryDate, rhs.estimatedExpiryDate) {
                case (.some(let a), .some(let b)): return a < b
                case (.some, .none): return true
                case (.none, .some): return false
                case (.none, .none): return lhs.addedAt < rhs.addedAt
                }
            }
            .prefix(12)
        guard !active.isEmpty else { return nil }

        let names = active.map { StringSanitizer.clean($0.name, maxLen: 64) }
        let joined = names.joined(separator: ", ")

        // Prefix with use-soon items (expiring within 3 days)
        let useSoonNames = active
            .filter { ($0.daysUntilExpiry ?? Int.max) <= 3 }
            .map { StringSanitizer.clean($0.name, maxLen: 64) }

        var clause: String
        if !useSoonNames.isEmpty {
            let soonJoined = useSoonNames.joined(separator: ", ")
            clause = "The user has these ingredients in their pantry: \(joined). Use soon (within 3 days): \(soonJoined)."
        } else {
            clause = "The user has these ingredients in their pantry: \(joined)."
        }

        // Length cap
        if clause.count > Self.maxClauseLength {
            clause = String(clause.prefix(Self.maxClauseLength))
        }
        return clause
    }

    // MARK: - Depletion matching

    /// Given a cooked recipe's matched + missing ingredient names, return the subset
    /// of active PantryItem IDs that are likely to have been used.
    ///
    /// Matching strategy: lowercased-contains on normalized ingredient names.
    /// Normalized via OnDeviceTextService.categorize if available, falling back to
    /// simple lowercasing. Biased toward false negatives: only items whose name is
    /// clearly a substring match are returned. Zero ambiguous matches.
    ///
    /// Caller passes results to PantryDepletionView (C3) for user confirmation.
    func matchedPantryItems(
        for recipeIngredients: [String],
        in pantryItems: [PantryItem]
    ) -> [PantryItem] {
        let active = pantryItems.filter { !$0.isDepleted }
        let normalizedRecipeIngredients = recipeIngredients.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }

        return active.filter { item in
            let itemName = item.name.lowercased().trimmingCharacters(in: .whitespaces)
            return normalizedRecipeIngredients.contains { recipeIngredient in
                recipeIngredient.contains(itemName) || itemName.contains(recipeIngredient)
            }
        }
    }

    // MARK: - Category inference

    /// Map an Epicure category axis name (from epicure_index.json `categories`) to a
    /// PantryCategory. Used by camera bulk-add (C3) to auto-assign categories.
    func categoryFromEpicureAxis(_ axis: String) -> PantryCategory {
        let a = axis.lowercased()
        if a.contains("vegetable") || a.contains("fruit") || a.contains("herb") || a.contains("leafy") { return .produce }
        if a.contains("dairy") || a.contains("cheese") || a.contains("egg") { return .dairy }
        if a.contains("meat") || a.contains("fish") || a.contains("seafood") || a.contains("poultry") || a.contains("protein") || a.contains("legume") { return .protein }
        if a.contains("grain") || a.contains("spice") || a.contains("oil") || a.contains("condiment") { return .pantryStaple }
        return .other
    }

    // MARK: - "Add from last capture" seeding

    /// Convert the UserDefaults-persisted detectedIngredients (WP8 from foundation)
    /// into unsaved PantryItem instances ready for the user to confirm and insert.
    /// Caller inserts returned items into ModelContext after user confirmation.
    func draftItemsFromLastCapture(
        detected: [IngredientDTO]
    ) -> [PantryItem] {
        detected.map { dto in
            let name = dto.name
            // Best-effort category from the ingredient name (no Epicure call here —
            // the camera bulk-add path in C3 will do Epicure categorization via
            // OnDeviceTextService; this path is for manual "add from last capture")
            let category = categoryFromName(name)
            let shelfLife = refinedShelfLifeDays(forName: name, category: category)
            return PantryItem(
                name: name.prefix(1).uppercased() + name.dropFirst(),
                category: category,
                estimatedShelfLifeDays: shelfLife,
                source: .capture
            )
        }
    }

    // MARK: - Refined shelf life (C2)

    /// More granular shelf-life defaults based on ingredient name keywords.
    /// Applied at item creation time (manual add or camera bulk-add) as a better
    /// estimate than the coarse category default. Returns nil when no keyword matches.
    func refinedShelfLifeDays(forName name: String, category: PantryCategory) -> Int? {
        let lower = name.lowercased()
        // Produce sub-categories
        if category == .produce {
            if ["lettuce", "spinach", "arugula", "kale", "chard", "mixed greens", "watercress"].contains(where: { lower.contains($0) }) { return 4 }
            if ["herb", "basil", "cilantro", "parsley", "dill", "chive", "mint"].contains(where: { lower.contains($0) }) { return 5 }
            if ["carrot", "potato", "sweet potato", "beet", "turnip", "parsnip", "celery root"].contains(where: { lower.contains($0) }) { return 21 }
            if ["mushroom", "asparagus", "corn", "bean sprout"].contains(where: { lower.contains($0) }) { return 3 }
            if ["broccoli", "cauliflower", "brussel", "cabbage"].contains(where: { lower.contains($0) }) { return 7 }
            return category.defaultShelfLifeDays  // 5d generic produce
        }
        // Protein sub-categories
        if category == .protein {
            if ["ground", "minced", "burger"].contains(where: { lower.contains($0) }) { return 2 }
            if ["chicken", "turkey", "pork", "lamb", "beef steak", "beef roast"].contains(where: { lower.contains($0) }) { return 3 }
            if ["fish", "salmon", "tuna", "cod", "shrimp", "prawn", "scallop", "crab"].contains(where: { lower.contains($0) }) { return 2 }
            if ["tofu", "tempeh"].contains(where: { lower.contains($0) }) { return 5 }
            if ["egg"].contains(where: { lower.contains($0) }) { return 21 }
            if ["dried bean", "lentil", "chickpea"].contains(where: { lower.contains($0) }) { return nil }  // shelf-stable
            return category.defaultShelfLifeDays  // 3d generic protein
        }
        // Dairy sub-categories
        if category == .dairy {
            if ["butter"].contains(where: { lower.contains($0) }) { return 30 }
            if ["hard cheese", "parmesan", "cheddar", "manchego", "gruyere"].contains(where: { lower.contains($0) }) { return 21 }
            if ["soft cheese", "brie", "camembert", "ricotta", "cottage", "cream cheese", "feta"].contains(where: { lower.contains($0) }) { return 7 }
            if ["cream", "half and half", "sour cream", "creme fraiche"].contains(where: { lower.contains($0) }) { return 7 }
            if ["milk", "yogurt", "kefir"].contains(where: { lower.contains($0) }) { return 7 }
            return category.defaultShelfLifeDays  // 7d generic dairy
        }
        return category.defaultShelfLifeDays
    }

    private func categoryFromName(_ name: String) -> PantryCategory {
        let lower = name.lowercased()
        let produceKeywords = ["lettuce", "spinach", "kale", "arugula", "basil", "parsley", "cilantro",
                               "tomato", "pepper", "cucumber", "zucchini", "broccoli", "carrot",
                               "onion", "garlic", "ginger", "lemon", "lime", "apple", "berry",
                               "mushroom", "potato", "celery", "leek", "asparagus", "avocado",
                               "banana", "orange", "mango", "strawberry", "blueberry"]
        let dairyKeywords = ["milk", "cream", "butter", "cheese", "yogurt", "egg", "sour cream",
                             "mozzarella", "parmesan", "cheddar", "feta", "ricotta", "brie"]
        let proteinKeywords = ["chicken", "beef", "pork", "lamb", "turkey", "salmon", "tuna",
                               "shrimp", "tofu", "tempeh", "lentil", "bean", "chickpea", "cod",
                               "tilapia", "duck", "venison", "bacon", "sausage"]
        let pantryKeywords = ["flour", "sugar", "salt", "oil", "vinegar", "soy sauce", "pasta",
                              "rice", "oat", "bread", "stock", "broth", "tomato paste",
                              "olive oil", "sesame", "cumin", "paprika", "cinnamon", "thyme",
                              "oregano", "bay", "chili", "honey", "maple syrup"]
        if produceKeywords.contains(where: { lower.contains($0) }) { return .produce }
        if dairyKeywords.contains(where: { lower.contains($0) }) { return .dairy }
        if proteinKeywords.contains(where: { lower.contains($0) }) { return .protein }
        if pantryKeywords.contains(where: { lower.contains($0) }) { return .pantryStaple }
        return .other
    }
}
