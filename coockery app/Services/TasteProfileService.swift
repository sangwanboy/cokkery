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
        let rated = sessions.filter { $0.rating != nil && $0.isComplete }
        guard rated.count >= Self.minimumRatedCooks else { return nil }

        var cuisineWeights: [String: Double] = [:]
        var flavorWeights: [String: Double] = [:]
        var highRatedMinutes: [Double] = []    // ratings 4-5
        var lowRatedMinutes: [Double] = []     // ratings 1-2

        for session in rated {
            guard let rating = session.rating,
                  let recipe = recipesByID[session.recipeID] else { continue }
            let weight = Double(rating)

            // Combine matched + missing ingredients; sanitize each name
            let allNames = (recipe.matchedIngredients + recipe.missingIngredients)
                .map { StringSanitizer.clean($0, maxLen: 64) }
                .filter { !$0.isEmpty }
            guard !allNames.isEmpty, let svc = epicure else { continue }

            let (flavors, cuisine) = svc.centroidFlavorAndCuisine(allNames)

            if let c = cuisine {
                // Strip axis prefix for readability ("Mediterranean" not "_Mediterranean")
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

        var parts: [String] = []

        // Top-2 cuisines by weighted score
        let topCuisines = cuisineWeights
            .sorted { $0.value > $1.value }
            .prefix(2)
            .map(\.key)
        if !topCuisines.isEmpty {
            parts.append("This user tends to enjoy \(topCuisines.joined(separator: " and ")) cooking.")
        }

        // Dominant flavor axis if it appears consistently (weight > 0)
        // Only emit if top flavor is unambiguous (top score > 1.5× second score)
        let topFlavors = flavorWeights.sorted { $0.value > $1.value }
        if let top = topFlavors.first,
           topFlavors.count < 2 || top.value > topFlavors[1].value * 1.5 {
            parts.append("They favor \(top.key) flavors.")
        }

        // Time preference
        if !highRatedMinutes.isEmpty, !lowRatedMinutes.isEmpty {
            let highAvg = highRatedMinutes.reduce(0, +) / Double(highRatedMinutes.count)
            let lowAvg  = lowRatedMinutes.reduce(0, +) / Double(lowRatedMinutes.count)
            if highAvg - lowAvg <= -10 {
                parts.append("They prefer quicker meals (under \(Int(highAvg)) min).")
            } else if highAvg - lowAvg >= 10 {
                parts.append("They enjoy longer, more involved cooks.")
            }
        }

        guard !parts.isEmpty else { return nil }

        var clause = "Taste context (from the user's cook history, on-device only): " + parts.joined(separator: " ")

        // Enforce token budget: truncate to top sentence only if over word limit
        let words = clause.split(separator: " ")
        if words.count > Self.maxWords {
            // Fall back to just the cuisine insight (always the first part)
            if let first = parts.first {
                clause = "Taste context (from the user's cook history): " + first
            }
        }

        return clause
    }
}
