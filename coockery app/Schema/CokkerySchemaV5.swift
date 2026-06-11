import Foundation
import SwiftData

/// V5 schema — activates H4 (chat persistence, rank 24, Phase 5 hardening).
/// Adds: CookingSession.chatTranscriptData (compact JSON blob, last 50 messages).
/// V5 references the LIVE top-level @Model classes.
/// When V6 ships, V5 must be frozen as nested copies following the V1/V2/V3/V4 pattern.
enum CokkerySchemaV5: VersionedSchema {
    static var versionIdentifier = Schema.Version(5, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self, PantryItem.self]
    }
}
