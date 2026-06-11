import Foundation
import SwiftData

enum RecipeDifficulty: String, Codable, CaseIterable {
    case easy, medium, hard
    var label: String { rawValue.capitalized }
}

@Model
final class Recipe {
    var id: UUID
    var name: String
    var summary: String
    var totalMinutes: Int
    var difficultyRaw: String
    // heroImageURL removed in V2 schema migration
    @Attribute(.externalStorage) var heroImageData: Data?
    var matchedIngredients: [String]
    var missingIngredients: [String]
    @Relationship(deleteRule: .cascade) var steps: [CookingStep]
    var isSaved: Bool
    var createdAt: Date
    /// Serving multiplier set from RecipePreviewView. Default 1.0 (unchanged).
    /// Affects display-only quantity rendering; step instructions are NOT modified.
    var scalingFactor: Double = 1.0

    var difficulty: RecipeDifficulty {
        get { RecipeDifficulty(rawValue: difficultyRaw) ?? .easy }
        set { difficultyRaw = newValue.rawValue }
    }

    var matchCount: Int { matchedIngredients.count }
    var totalIngredientCount: Int { matchedIngredients.count + missingIngredients.count }

    init(
        id: UUID = UUID(),
        name: String,
        summary: String,
        totalMinutes: Int,
        difficulty: RecipeDifficulty = .easy,
        heroImageData: Data? = nil,
        matchedIngredients: [String] = [],
        missingIngredients: [String] = [],
        steps: [CookingStep] = [],
        isSaved: Bool = false,
        createdAt: Date = .now,
        scalingFactor: Double = 1.0
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.totalMinutes = totalMinutes
        self.difficultyRaw = difficulty.rawValue
        self.heroImageData = heroImageData
        self.matchedIngredients = matchedIngredients
        self.missingIngredients = missingIngredients
        self.steps = steps
        self.isSaved = isSaved
        self.createdAt = createdAt
        self.scalingFactor = scalingFactor
    }
}

struct RecipeDTO: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var summary: String
    var totalMinutes: Int
    var difficulty: RecipeDifficulty
    var heroImageURL: URL?     // wire-format field; kept for RecipeParsingTests golden coverage
    var matchedIngredients: [String]
    var missingIngredients: [String]
    var steps: [CookingStepDTO]
    /// True when Epicure grounding contributed a non-empty pairingClause to this recipe's
    /// generation call. Wire-format only — not persisted to SwiftData Recipe @Model.
    var epicureGrounded: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, name
        case summary = "description"
        case totalMinutes, difficulty, heroImageURL
        case matchedIngredients, missingIngredients, steps
        // epicureGrounded is NOT in CodingKeys — it is set by GeminiClient post-decode,
        // not read from JSON (Gemini does not return it).
    }

    init(
        id: UUID = UUID(),
        name: String,
        summary: String,
        totalMinutes: Int,
        difficulty: RecipeDifficulty = .easy,
        heroImageURL: URL? = nil,
        matchedIngredients: [String] = [],
        missingIngredients: [String] = [],
        steps: [CookingStepDTO] = [],
        epicureGrounded: Bool = false
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.totalMinutes = totalMinutes
        self.difficulty = difficulty
        self.heroImageURL = heroImageURL
        self.matchedIngredients = matchedIngredients
        self.missingIngredients = missingIngredients
        self.steps = steps
        self.epicureGrounded = epicureGrounded
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        self.name = try c.decode(String.self, forKey: .name)
        self.summary = (try? c.decode(String.self, forKey: .summary)) ?? ""
        self.totalMinutes = (try? c.decode(Int.self, forKey: .totalMinutes)) ?? 0
        let raw = (try? c.decode(String.self, forKey: .difficulty)) ?? "easy"
        self.difficulty = RecipeDifficulty(rawValue: raw.lowercased()) ?? .easy
        self.heroImageURL = try? c.decode(URL.self, forKey: .heroImageURL)
        self.matchedIngredients = (try? c.decode([String].self, forKey: .matchedIngredients)) ?? []
        self.missingIngredients = (try? c.decode([String].self, forKey: .missingIngredients)) ?? []
        self.steps = (try? c.decode([CookingStepDTO].self, forKey: .steps)) ?? []
    }

    init(from model: Recipe) {
        self.id = model.id
        self.name = model.name
        self.summary = model.summary
        self.totalMinutes = model.totalMinutes
        self.difficulty = model.difficulty
        self.heroImageURL = nil    // heroImageURL dropped from @Model Recipe in V2; wire-format field retained
        self.matchedIngredients = model.matchedIngredients
        self.missingIngredients = model.missingIngredients
        self.steps = model.steps
            .sorted(by: { $0.order < $1.order })
            .map(CookingStepDTO.init(from:))
    }
}

extension RecipeDTO {
    /// Returns true when the recipe has at most `threshold` missing ingredients that
    /// are not covered by the active pantry. Used to show the "Almost there" badge.
    func isAlmostThereWith(pantryItems: [PantryItem], threshold: Int = 2) -> Bool {
        let activeNames = Set(pantryItems.filter { !$0.isDepleted }.map { $0.name.lowercased() })
        let trulyMissing = missingIngredients.filter { ingredient in
            let lower = ingredient.lowercased()
            return !activeNames.contains(where: { active in
                lower.contains(active) || active.contains(lower)
            })
        }
        return !trulyMissing.isEmpty && trulyMissing.count <= threshold
    }
}

extension Recipe {
    convenience init(dto: RecipeDTO) {
        let stepModels = dto.steps.map(CookingStep.init(dto:))
        self.init(
            id: dto.id,
            name: dto.name,
            summary: dto.summary,
            totalMinutes: dto.totalMinutes,
            difficulty: dto.difficulty,
            matchedIngredients: dto.matchedIngredients,
            missingIngredients: dto.missingIngredients,
            steps: stepModels
        )
    }
}
