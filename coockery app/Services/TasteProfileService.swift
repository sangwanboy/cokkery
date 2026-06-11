import Foundation
import SwiftData

/// On-device taste profile derived from the user's rated cook history.
/// Reads completed + rated CookingSession records, cross-references the matching
/// Recipe ingredients with EpicurePairingService axes, and emits a short prose
/// clause suitable for injection into Gemini recipe-suggestion prompts.
///
/// All computation is on-device and synchronous (Epicure is pure dot products).
/// The output is advisory context, not prescriptive filtering.
@MainActor
final class TasteProfileService {
    static let shared = TasteProfileService()
    private init() {}

    private let epicure: EpicurePairingService? = EpicurePairingService.shared

    /// Minimum rated cooks required before a clause is emitted.
    /// Matches roadmap rank 11 gate.
    static let minimumRatedCooks = 3

    /// Maximum word count for the emitted clause (~60 tokens).
    static let maxWords = 45

    // MARK: - Structured taste profile (CP1)

    /// Structured taste signals derived from the same math as tasteClause.
    /// This is the new source of truth; tasteClause now composes from it.
    struct StructuredTasteProfile {
        struct CuisineSignal {
            let label: String
            let weight: Double
        }
        let topCuisines: [CuisineSignal]         // max 3, sorted by weight descending
        let dominantFlavorLean: String?          // nil = no unambiguous dominant
        let timePreference: CulinaryProfile.TasteSection.TimePreference
        let ratedCookCount: Int
    }

    /// Returns a structured profile, or nil when the rated-cook gate is not met.
    /// All computation is identical to tasteClause — this is the single source of truth.
    func structuredProfile(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe]
    ) -> StructuredTasteProfile? {
        let rated = sessions.filter { $0.rating != nil && $0.isComplete }
        guard rated.count >= Self.minimumRatedCooks else { return nil }

        var cuisineWeights: [String: Double] = [:]
        var flavorWeights: [String: Double] = [:]
        var highRatedMinutes: [Double] = []
        var lowRatedMinutes: [Double] = []

        for session in rated {
            guard let rating = session.rating,
                  let recipe = recipesByID[session.recipeID] else { continue }
            let weight = Double(rating)
            let allNames = (recipe.matchedIngredients + recipe.missingIngredients)
                .map { StringSanitizer.clean($0, maxLen: 64) }
                .filter { !$0.isEmpty }
            guard !allNames.isEmpty, let svc = epicure else { continue }
            let (flavors, cuisine) = svc.centroidFlavorAndCuisine(allNames)
            if let c = cuisine {
                let label = c.axis.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
                cuisineWeights[label, default: 0] += weight
            }
            for fl in flavors {
                let label = fl.axis.replacingOccurrences(of: "cf_", with: "")
                flavorWeights[label, default: 0] += weight
            }
            let minutes = Double(recipe.totalMinutes)
            if rating >= 4 { highRatedMinutes.append(minutes) }
            if rating <= 2 { lowRatedMinutes.append(minutes) }
        }

        // Top-3 cuisines
        let sortedCuisines = cuisineWeights.sorted { $0.value > $1.value }.prefix(3)
        let cuisineSignals = sortedCuisines.map {
            StructuredTasteProfile.CuisineSignal(label: $0.key, weight: $0.value)
        }

        // Dominant flavor (same unambiguity test as tasteClause)
        let topFlavors = flavorWeights.sorted { $0.value > $1.value }
        let dominantFlavor: String?
        if let top = topFlavors.first,
           topFlavors.count < 2 || top.value > topFlavors[1].value * 1.5 {
            dominantFlavor = top.key
        } else {
            dominantFlavor = nil
        }

        // Time preference
        let timePref: CulinaryProfile.TasteSection.TimePreference
        if !highRatedMinutes.isEmpty, !lowRatedMinutes.isEmpty {
            let highAvg = highRatedMinutes.reduce(0, +) / Double(highRatedMinutes.count)
            let lowAvg  = lowRatedMinutes.reduce(0, +) / Double(lowRatedMinutes.count)
            if highAvg - lowAvg <= -10 { timePref = .quick }
            else if highAvg - lowAvg >= 10 { timePref = .leisurely }
            else { timePref = .neutral }
        } else {
            timePref = .neutral
        }

        return StructuredTasteProfile(
            topCuisines: cuisineSignals,
            dominantFlavorLean: dominantFlavor,
            timePreference: timePref,
            ratedCookCount: rated.count
        )
    }

    /// Returns a taste-context clause ready for prompt injection, or nil when the
    /// gate condition is not met or no useful signal exists.
    ///
    /// - Parameters:
    ///   - sessions: All CookingSession records (pass the @Query result from the caller).
    ///   - recipesByID: All Recipe records keyed by id (build from the @Query result).
    func tasteClause(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe]
    ) -> String? {
        guard let profile = structuredProfile(sessions: sessions, recipesByID: recipesByID) else { return nil }

        var parts: [String] = []

        // Top-2 cuisines (same output as before)
        let topCuisines = profile.topCuisines.prefix(2).map(\.label)
        if !topCuisines.isEmpty {
            parts.append("This user tends to enjoy \(topCuisines.joined(separator: " and ")) cooking.")
        }

        // Dominant flavor
        if let flavor = profile.dominantFlavorLean {
            parts.append("They favor \(flavor) flavors.")
        }

        // Time preference
        switch profile.timePreference {
        case .quick:
            // Reconstruct the same "under N min" text: re-derive highAvg from sessions
            // rather than storing it in the struct (struct stays minimal).
            let rated = sessions.filter { $0.rating != nil && $0.isComplete }
            var highRatedMinutes: [Double] = []
            for session in rated {
                guard let rating = session.rating, rating >= 4,
                      let recipe = recipesByID[session.recipeID] else { continue }
                highRatedMinutes.append(Double(recipe.totalMinutes))
            }
            if !highRatedMinutes.isEmpty {
                let highAvg = highRatedMinutes.reduce(0, +) / Double(highRatedMinutes.count)
                parts.append("They prefer quicker meals (under \(Int(highAvg)) min).")
            }
        case .leisurely:
            parts.append("They enjoy longer, more involved cooks.")
        case .neutral:
            break
        }

        guard !parts.isEmpty else { return nil }
        var clause = "Taste context (from the user's cook history, on-device only): " + parts.joined(separator: " ")
        let words = clause.split(separator: " ")
        if words.count > Self.maxWords {
            if let first = parts.first {
                clause = "Taste context (from the user's cook history): " + first
            }
        }
        return clause
    }
}
