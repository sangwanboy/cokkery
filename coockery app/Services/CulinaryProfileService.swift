import Foundation
import SwiftData

/// Assembles a CulinaryProfile from caller-supplied SwiftData query results and
/// UserDefaults-backed preference stores. Never queries SwiftData directly.
/// @MainActor because EquipmentPreferences.shared is @MainActor @Observable.
@MainActor
final class CulinaryProfileService {
    static let shared = CulinaryProfileService()
    private init() {}

    private let taste = TasteProfileService.shared

    /// Build a complete CulinaryProfile from the caller's @Query results.
    ///
    /// - Parameters:
    ///   - sessions: All CookingSession records from the caller's @Query.
    ///   - recipesByID: All Recipe records keyed by id (build from the caller's @Query result).
    ///   - pantryItems: All PantryItem records from the caller's @Query.
    func build(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe],
        pantryItems: [PantryItem]
    ) -> CulinaryProfile {
        let tasteSection = buildTasteSection(sessions: sessions, recipesByID: recipesByID)
        let kitchenSection = buildKitchenSection(pantryItems: pantryItems)
        let cookingSection = buildCookingSection(sessions: sessions, recipesByID: recipesByID)
        return CulinaryProfile(
            tasteSection: tasteSection,
            kitchenSection: kitchenSection,
            cookingSection: cookingSection
        )
    }

    // MARK: - Section builders

    private func buildTasteSection(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe]
    ) -> CulinaryProfile.TasteSection? {
        guard let sp = taste.structuredProfile(sessions: sessions, recipesByID: recipesByID) else {
            return nil
        }
        // Normalize weights relative to the top cuisine in this result set
        let maxWeight = sp.topCuisines.first?.weight ?? 1.0
        let affinities = sp.topCuisines.map { cs in
            CulinaryProfile.TasteSection.CuisineAffinity(
                label: cs.label,
                weight: cs.weight,
                normalizedWeight: maxWeight > 0 ? cs.weight / maxWeight : 0
            )
        }
        return CulinaryProfile.TasteSection(
            topCuisines: affinities,
            dominantFlavorLean: sp.dominantFlavorLean,
            timePreference: sp.timePreference,
            ratedCookCount: sp.ratedCookCount
        )
    }

    private func buildKitchenSection(pantryItems: [PantryItem]) -> CulinaryProfile.KitchenSection {
        let active = pantryItems.filter { !$0.isDepleted }
        let staples = active.filter { $0.category == .pantryStaple }
        let perishables = active.filter { $0.category != .pantryStaple }

        // Top-3 oldest perishables: those with a known expiry, sorted by days ascending
        // (most urgent first). If fewer than 3 have known expiry, pad with unknown-expiry items.
        let withExpiry = perishables
            .filter { $0.estimatedExpiryDate != nil }
            .sorted { ($0.daysUntilExpiry ?? Int.max) < ($1.daysUntilExpiry ?? Int.max) }
        let withoutExpiry = perishables.filter { $0.estimatedExpiryDate == nil }
        let oldestCandidates = Array((withExpiry + withoutExpiry).prefix(3))
        let oldestPerishables = oldestCandidates.map {
            CulinaryProfile.KitchenSection.OldestPerishable(
                name: StringSanitizer.clean($0.name, maxLen: 48),
                daysUntilExpiry: $0.daysUntilExpiry,
                agingLabel: $0.agingLabel
            )
        }

        let equipment = EquipmentPreferences.shared.enabled
            .sorted { $0.rawValue < $1.rawValue }
            .map { $0.displayName }

        return CulinaryProfile.KitchenSection(
            equipment: equipment,
            totalActiveItems: active.count,
            stapleCount: staples.count,
            perishableCount: perishables.count,
            oldestPerishables: oldestPerishables,
            restockPendingCount: active.filter { $0.restockRequested }.count
        )
    }

    private func buildCookingSection(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe]
    ) -> CulinaryProfile.CookingSection {
        let completed = sessions.filter { $0.isComplete }
        let abandoned = sessions.filter { $0.endedAt != nil && !$0.isComplete }

        // Cooks in last 7 calendar days (any session that started within 7 days)
        let sevenDaysAgo = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .distantPast
        let recentCooks = sessions.filter { $0.startedAt >= sevenDaysAgo }

        // Rated completed cooks (for below-gate progress indicator)
        let ratedCompletedCount = completed.filter { $0.rating != nil }.count

        // Top-rated dish names: rating >= 4, complete, distinct recipeName, most recent first
        let topRated = completed
            .filter { ($0.rating ?? 0) >= 4 }
            .sorted { $0.startedAt > $1.startedAt }
        var seenNames = Set<String>()
        var topDishNames: [String] = []
        for session in topRated {
            let name = StringSanitizer.clean(session.recipeName, maxLen: 64)
            guard !name.isEmpty, !seenNames.contains(name) else { continue }
            seenNames.insert(name)
            topDishNames.append(name)
            if topDishNames.count == 3 { break }
        }

        return CulinaryProfile.CookingSection(
            totalCooks: sessions.count,
            completedCooks: completed.count,
            abandonedCooks: abandoned.count,
            cooksInLast7Days: recentCooks.count,
            topRatedDishNames: topDishNames,
            ratedCookCount: ratedCompletedCount
        )
    }
}
