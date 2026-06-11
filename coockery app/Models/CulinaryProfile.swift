import Foundation

/// Computed-on-demand snapshot of everything Cokkery knows about the user's cooking
/// identity. Never persisted — regenerated each time ProfileView appears.
/// All fields are read-only products of existing SwiftData models and UserDefaults stores.
struct CulinaryProfile: Hashable {

    // MARK: Taste section (requires >= 3 rated cooks via TasteProfileService gate)
    struct TasteSection: Hashable {
        struct CuisineAffinity: Hashable {
            let label: String       // e.g. "Mediterranean", "East Asian"
            let weight: Double      // raw weighted score from TasteProfileService
            let normalizedWeight: Double  // 0..1 relative to top cuisine in this result set
        }
        let topCuisines: [CuisineAffinity]       // max 3, sorted by weight descending
        let dominantFlavorLean: String?           // nil = no unambiguous dominant flavor
        let timePreference: TimePreference        // .quick / .leisurely / .neutral
        let ratedCookCount: Int                   // count of complete + rated sessions

        enum TimePreference: String, Hashable {
            case quick       // high-rated avg < low-rated avg by >= 10 min
            case leisurely   // high-rated avg > low-rated avg by >= 10 min
            case neutral
        }
    }

    // MARK: Kitchen section (always available)
    struct KitchenSection: Hashable {
        let equipment: [String]          // display names from EquipmentPreferences.enabled, sorted
        let totalActiveItems: Int        // non-depleted PantryItems
        let stapleCount: Int             // PantryCategory.pantryStaple, non-depleted
        let perishableCount: Int         // all other non-depleted categories
        let oldestPerishables: [OldestPerishable]   // top 3 by proximity to expiry
        let restockPendingCount: Int     // restockRequested == true && !isDepleted

        struct OldestPerishable: Hashable {
            let name: String
            let daysUntilExpiry: Int?    // nil = unknown shelf life
            let agingLabel: String?      // "Use soon" / "Use now" / nil
        }
    }

    // MARK: Cooking section (always available)
    struct CookingSection: Hashable {
        let totalCooks: Int              // all CookingSessions
        let completedCooks: Int          // isComplete == true
        let abandonedCooks: Int          // endedAt != nil && !isComplete
        let cooksInLast7Days: Int        // startedAt within last 7 calendar days
        let topRatedDishNames: [String]  // up to 3, rating >= 4, distinct recipeName, most recent first
        let ratedCookCount: Int          // complete sessions with non-nil rating (for below-gate progress)
    }

    // MARK: Top-level
    let tasteSection: TasteSection?      // nil when < 3 rated cooks (gate not met)
    let kitchenSection: KitchenSection
    let cookingSection: CookingSection

    /// SHA-256-truncated hash of the profile used as cache key for prose generation.
    /// Changes whenever any section changes, triggering prose regeneration.
    var contentHash: String {
        // Encode the Hashable value into a stable string; use String(reflecting:) to
        // include all fields. SHA-256 is overkill; a djb2 hash of the string is enough
        // because this key never leaves the device and collisions just mean stale prose.
        var h: UInt64 = 5381
        for byte in String(reflecting: self).utf8 {
            h = h &* 33 &+ UInt64(byte)
        }
        return String(format: "%016llx", h)
    }
}
