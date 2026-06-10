import Foundation
import SwiftData

/// V2 schema — the current (post-migration) schema.
/// Drops: Ingredient, ChatMessage, CookingSession.chatHistory, Recipe.heroImageURL.
/// References the live top-level @Model classes (not copies).
enum CokkerySchemaV2: VersionedSchema {
    static var versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self]   // Ingredient + ChatMessage dropped
    }
}

// V3/V4 are RESERVED — commented out to avoid ambiguous identical-shape hashes.
// Track B (rank 10) uncomments CokkerySchemaV3 (CookingSession.rating:Int?, notes:String?; Recipe.scalingFactor:Double?),
//   adds it to CokkeryMigrationPlan.schemas, and appends a migrateV2toV3 stage.
// Track C (rank 13) does the same for CokkerySchemaV4 (+ PantryItem).
//
// enum CokkerySchemaV3: VersionedSchema { ... }
// enum CokkerySchemaV4: VersionedSchema { ... }
