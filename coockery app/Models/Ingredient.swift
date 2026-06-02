import Foundation
import SwiftData

@Model
final class Ingredient {
    var id: UUID
    var name: String
    var confidence: Double

    init(id: UUID = UUID(), name: String, confidence: Double = 1.0) {
        self.id = id
        self.name = name
        self.confidence = confidence
    }
}

struct IngredientDTO: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var confidence: Double

    init(id: UUID = UUID(), name: String, confidence: Double = 1.0) {
        self.id = id
        self.name = name
        self.confidence = confidence
    }

    init(from model: Ingredient) {
        self.id = model.id
        self.name = model.name
        self.confidence = model.confidence
    }
}

extension Ingredient {
    convenience init(dto: IngredientDTO) {
        self.init(id: dto.id, name: dto.name, confidence: dto.confidence)
    }
}
