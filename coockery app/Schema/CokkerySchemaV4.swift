import Foundation
import SwiftData

/// V4 schema — activates Track C (Living Pantry, rank 13, 2026-06-10).
/// Adds: PantryItem (manual pantry inventory with shelf-life tracking).
/// V4 references the LIVE top-level @Model classes plus the new PantryItem.
/// When V5 ships (Track D MealPlan), V4 must be frozen as nested copies following
/// the V1/V2/V3 pattern.
enum CokkerySchemaV4: VersionedSchema {
    static var versionIdentifier = Schema.Version(4, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self, PantryItem.self]
    }
}

// V5 reserved — Track D (rank 17): + MealPlan, MealSlot
// enum CokkerySchemaV5: VersionedSchema { ... }
