import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Generates a 2-3 sentence warm prose portrait of the user's culinary identity.
/// Uses on-device Foundation Models when available; falls back to a deterministic
/// template composed from CulinaryProfile structured data.
///
/// Privacy: NEVER networked. The prose is generated entirely on-device from data
/// that never leaves the iPhone. This is a privacy showcase.
///
/// Caching: generated prose is cached in UserDefaults keyed by the profile's
/// contentHash. The cache is invalidated automatically when profile data changes.
@MainActor
final class CulinaryProseService {
    static let shared = CulinaryProseService()
    private init() {}

    private let cacheKey = "CulinaryProseService.cache.v1"  // [hash: prose] JSON dict

    // MARK: - Public API

    /// Returns cached prose if the profile hash matches, otherwise generates new prose.
    /// Never throws — falls back gracefully to template prose on any error.
    func prose(for profile: CulinaryProfile) async -> String {
        let hash = profile.contentHash

        // Cache hit
        if let cached = cachedProse(for: hash) { return cached }

        // Generate
        let generated = await generate(profile: profile)
        cacheProse(generated, for: hash)
        return generated
    }

    // MARK: - Generation

    private func generate(profile: CulinaryProfile) async -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            if let prose = await foundationModelsProse(profile: profile) {
                return prose
            }
        }
        #endif
        return templateProse(profile: profile)
    }

    // MARK: - Foundation Models path

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func foundationModelsProse(profile: CulinaryProfile) async -> String? {
        let prompt = buildPrompt(profile: profile)
        guard !prompt.isEmpty else { return nil }
        do {
            let session = LanguageModelSession(instructions: """
            You write warm, personal culinary profile summaries for a cooking app.
            Given structured facts about a user's cooking history, write EXACTLY 2-3 sentences.
            Tone: warm, specific, observational — like a friend describing their cooking style.
            Do NOT mention "AI", "on-device", "data", "profile", "algorithm", or "Cokkery".
            Do NOT use generic superlatives like "passionate" or "amazing".
            Output the sentences only, no preamble, no quotes.
            Max 60 words total.
            """)
            let response = try await session.respond(to: prompt)
            let text = response.content
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\"", with: "\u{201D}")
            let words = text.split(separator: " ")
            // Sanity checks: non-empty, word-budget respected, looks like sentences
            guard !text.isEmpty, words.count <= 75, text.contains(".") else { return nil }
            return text
        } catch {
            return nil
        }
    }

    @available(iOS 26.0, *)
    private func buildPrompt(profile: CulinaryProfile) -> String {
        var facts: [String] = []

        if let taste = profile.tasteSection {
            let cuisines = taste.topCuisines.prefix(2).map(\.label).joined(separator: " and ")
            if !cuisines.isEmpty {
                facts.append("Cuisine preferences: \(cuisines).")
            }
            if let flavor = taste.dominantFlavorLean {
                facts.append("Dominant flavor lean: \(flavor).")
            }
            switch taste.timePreference {
            case .quick:   facts.append("Prefers quick weeknight meals.")
            case .leisurely: facts.append("Enjoys longer, more involved cooks.")
            case .neutral: break
            }
            facts.append("Has completed and rated \(taste.ratedCookCount) cooks.")
        }

        let cooking = profile.cookingSection
        if cooking.completedCooks > 0 {
            facts.append("Total completed cooks: \(cooking.completedCooks).")
        }
        if cooking.cooksInLast7Days > 0 {
            facts.append("Cooked \(cooking.cooksInLast7Days) time(s) in the last week.")
        }
        if !cooking.topRatedDishNames.isEmpty {
            // Sanitize before prompt injection
            let names = cooking.topRatedDishNames
                .map { StringSanitizer.clean($0, maxLen: 48) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            facts.append("Highly-rated dishes: \(names).")
        }

        let kitchen = profile.kitchenSection
        if kitchen.totalActiveItems > 0 {
            facts.append("Pantry has \(kitchen.totalActiveItems) active ingredient(s).")
        }
        if kitchen.stapleCount > 0 {
            facts.append("Pantry staples count: \(kitchen.stapleCount).")
        }

        guard !facts.isEmpty else { return "" }
        return "User cooking facts:\n" + facts.joined(separator: "\n")
    }
    #endif

    // MARK: - Deterministic template fallback

    /// Generates a 2-3 sentence portrait purely from structured data.
    /// Deterministic: same input → same output, always. Used when Foundation Models
    /// is unavailable and as the test oracle for `CulinaryProseServiceTests`.
    func templateProse(profile: CulinaryProfile) -> String {
        var sentences: [String] = []

        // Sentence 1: taste identity or activity description
        if let taste = profile.tasteSection, !taste.topCuisines.isEmpty {
            let cuisines = taste.topCuisines.prefix(2).map(\.label)
            let cuisineText = cuisines.count == 1 ? cuisines[0] : "\(cuisines[0]) and \(cuisines[1])"
            switch taste.timePreference {
            case .quick:
                sentences.append("You cook quick \(cuisineText.lowercased()) on weeknights.")
            case .leisurely:
                sentences.append("You love taking your time with \(cuisineText.lowercased()) cooking.")
            case .neutral:
                sentences.append("You\u{2019}re a fan of \(cuisineText.lowercased()) cooking.")
            }
        } else {
            let n = profile.cookingSection.completedCooks
            sentences.append(n == 0
                ? "You haven\u{2019}t finished a cook yet \u{2014} your profile grows as you cook."
                : "You\u{2019}ve completed \(n) cook\(n == 1 ? "" : "s") so far.")
        }

        // Sentence 2: pantry insight
        let kitchen = profile.kitchenSection
        if let oldest = kitchen.oldestPerishables.first {
            sentences.append("Your pantry says \(oldest.name.lowercased()) is near.")
        } else if kitchen.totalActiveItems > 0 {
            sentences.append("Your pantry has \(kitchen.totalActiveItems) ingredient\(kitchen.totalActiveItems == 1 ? "" : "s") ready to go.")
        }

        // Sentence 3: flavor lean if available and we have room
        if let taste = profile.tasteSection, let flavor = taste.dominantFlavorLean {
            sentences.append("Your flavor lean runs \(flavor).")
        } else if !profile.cookingSection.topRatedDishNames.isEmpty {
            let dish = profile.cookingSection.topRatedDishNames[0]
            sentences.append("You rated \(dish) highly.")
        }

        return sentences.prefix(3).joined(separator: " ")
    }

    // MARK: - Cache (UserDefaults dict keyed by profile hash)

    private func cachedProse(for hash: String) -> String? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        return dict[hash]
    }

    private func cacheProse(_ prose: String, for hash: String) {
        var dict: [String: String]
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let existing = try? JSONDecoder().decode([String: String].self, from: data) {
            dict = existing
        } else {
            dict = [:]
        }
        // Keep cache compact — evict all but the 3 most recent hashes.
        // Since we don't store timestamps, the simplest policy is: replace old keys when
        // dict exceeds 3 entries (new hash wins; old entries are for stale profiles).
        if dict.count >= 3 {
            dict.removeAll()
        }
        dict[hash] = prose
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}
