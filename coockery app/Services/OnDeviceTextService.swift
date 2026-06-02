import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// On-device text intelligence using Apple's iOS 26 Foundation Models framework.
///
/// This is an **augmentation layer, never a replacement** for the Gemini/Vertex backend.
/// Apple's on-device model is a ~3B-parameter text-only model optimized for summarization,
/// extraction, and classification — it is explicitly NOT for world knowledge, complex
/// reasoning, or vision. So the heavy lifting (ingredient *detection* from a photo, recipe
/// *creation*, doneness *vision* checks, hero-image generation) stays on the cloud client.
/// This service only handles small, private, offline-friendly text shaping.
///
/// Everything is guarded three ways so it is safe on every device and SDK:
///   1. `#if canImport(FoundationModels)` — compiles even if the framework is absent.
///   2. `if #available(iOS 26.0, *)` — runtime OS gate.
///   3. `SystemLanguageModel.default.availability == .available` — device + download gate
///      (the framework is limited to Apple-Intelligence-capable hardware, and the model
///      must be downloaded and enabled).
///
/// Every method returns `nil` (or the input unchanged) when the model is unavailable, so
/// callers transparently fall back to their existing behavior.
final class OnDeviceTextService {
    static let shared = OnDeviceTextService()
    private init() {}

    /// Whether the on-device model can be used right now. Drives "private, on-device AI"
    /// UI affordances and lets callers skip the async hop entirely when it's off.
    var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return SystemLanguageModel.default.availability == .available
        }
        #endif
        return false
    }

    /// Condense a long step instruction into an ultra-short glance label (2–5 words) for the
    /// Live Activity / Dynamic Island, where space is tiny. Returns `nil` when unavailable —
    /// callers then keep using the recipe's own short `label` (which may itself be nil, i.e.
    /// identical to today's behavior, so there is zero regression).
    func glanceLabel(for instruction: String) async -> String? {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            do {
                let session = LanguageModelSession(instructions: """
                You write ultra-short labels for a cooking timer's Live Activity glance.
                Given one step instruction, reply with ONLY a 2-to-5-word imperative label in \
                Title Case. No period, no quotes, no extra words.
                Example: "Sear the chicken skin-side down for about 6 minutes" -> Sear Chicken Skin-Side
                Example: "Let the dough rest, covered, for 30 minutes" -> Rest The Dough
                """)
                let response = try await session.respond(to: trimmed)
                let text = response.content
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "\"", with: "")
                return text.isEmpty ? nil : String(text.prefix(40))
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    /// Group raw ingredient names into pantry sections (Produce, Dairy, Protein, Pantry,
    /// Spices, Other) for a cleaner verification list. Returns `nil` when unavailable so the
    /// caller keeps the original flat list. Pure classification — within the model's limits.
    func categorize(ingredients: [String]) async -> [String: [String]]? {
        let names = ingredients
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !names.isEmpty else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            do {
                let session = LanguageModelSession(instructions: """
                You sort grocery ingredients into pantry sections. Allowed sections, in order:
                Produce, Protein, Dairy, Pantry, Spices, Other.
                Reply with one line per ingredient in the exact format `Section: ingredient`,
                using only the allowed section names. No commentary, no blank lines.
                """)
                let prompt = "Sort these:\n" + names.joined(separator: "\n")
                let response = try await session.respond(to: prompt)
                return Self.parseCategories(response.content, knownNames: names)
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    /// Parse `Section: ingredient` lines into a section→names map, keeping only ingredients
    /// the model was actually given (guards against hallucinated additions).
    static func parseCategories(_ raw: String, knownNames: [String]) -> [String: [String]] {
        let allowed = ["Produce", "Protein", "Dairy", "Pantry", "Spices", "Other"]
        let knownLower = Set(knownNames.map { $0.lowercased() })
        var out: [String: [String]] = [:]
        for line in raw.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard parts.count == 2 else { continue }
            let section = allowed.first { $0.caseInsensitiveCompare(parts[0]) == .orderedSame } ?? "Other"
            let name = parts[1]
            guard knownLower.contains(name.lowercased()) else { continue }
            out[section, default: []].append(name)
        }
        return out
    }
}
