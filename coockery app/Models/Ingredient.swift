import Foundation

// @Model Ingredient removed in V2 schema migration.
// The Ingredient.convenience init(dto:) is also removed (parameter type no longer exists).

struct IngredientDTO: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var confidence: Double

    init(id: UUID = UUID(), name: String, confidence: Double = 1.0) {
        self.id = id
        self.name = name
        self.confidence = confidence
    }
    // IngredientDTO.init(from model: Ingredient) removed — Ingredient @Model no longer exists.
}
