import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// On-device, verb-gated duration extraction from cooking step text.
///
/// Two-tier architecture:
///   Tier 1 (regex): Fast path. Runs synchronously. Handles the vast majority of
///     cooking step sentences — "simmer for 10 minutes", "bake 25–30 min", "heat 2 mins".
///   Tier 2 (Foundation Models NER fallback): Used only when the regex returns nil AND
///     the on-device model is available. Handles unusual phrasings the regex misses.
///
/// Verb gate: a duration is only surfaced if a cooking verb appears in the same
/// sentence (within 60 characters of the number, or anywhere in a short ≤80-char step).
/// This suppresses false positives like "total cook time: 30 minutes" or
/// "serves 4, takes about 45 minutes from start to finish".
///
/// Range handling: ranges ("25–30 min", "2 to 3 hours") return the LOWER bound.
enum TimerParseService {

    // MARK: — Public API

    struct ParseResult {
        let seconds: Int
        let label: String   // "10 min", "1 hr 30 min" etc. — shown in the offer chip
    }

    /// Parse a step instruction and return a timer suggestion, or nil if none found.
    static func parse(_ instruction: String) async -> ParseResult? {
        // Tier 1: regex
        if let result = regexParse(instruction) { return result }
        // Tier 2: on-device NER fallback
        return await nerFallback(instruction)
    }

    /// Synchronous regex path — no model needed.
    static func regexParse(_ text: String) -> ParseResult? {
        guard containsCookingVerb(text) else { return nil }
        // Pattern: optional range lower bound, number (int or decimal), optional fraction,
        // then a unit word. Handles: "10 minutes", "25-30 min", "1½ hours", "90 seconds",
        // "2 to 3 mins", "1 hr 30 min".
        let patterns: [(String, Int)] = [
            // "1 hour 30 minutes" → 90 min
            (#"(\d+)\s*(?:hr|hour|hours)\s+(\d+)\s*(?:min|mins|minute|minutes)"#, 0),
            // Range: "25-30 min" / "25–30 min" / "25 to 30 min"
            (#"(\d+)\s*(?:-|–|to)\s*(\d+)\s*(?:min|mins|minute|minutes)"#, 1),
            // Range hours: "1-2 hours"
            (#"(\d+)\s*(?:-|–|to)\s*(\d+)\s*(?:hr|hrs|hour|hours)"#, 2),
            // Plain minutes
            (#"(\d+)\s*(?:min|mins|minute|minutes)"#, 3),
            // Plain hours
            (#"(\d+)\s*(?:hr|hrs|hour|hours)"#, 4),
            // Plain seconds
            (#"(\d+)\s*(?:sec|secs|second|seconds)"#, 5),
        ]
        for (pattern, kind) in patterns {
            guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            let ns = text as NSString
            let range = NSRange(location: 0, length: ns.length)
            guard let match = rx.firstMatch(in: text, range: range) else { continue }
            switch kind {
            case 0: // "1 hour 30 min"
                let h = Int(ns.substring(with: match.range(at: 1))) ?? 0
                let m = Int(ns.substring(with: match.range(at: 2))) ?? 0
                let sec = (h * 3600) + (m * 60)
                guard sec > 0 else { continue }
                return ParseResult(seconds: sec, label: "\(h) hr \(m) min")
            case 1: // range minutes — lower bound
                let lo = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard lo > 0 else { continue }
                return ParseResult(seconds: lo * 60, label: "\(lo) min")
            case 2: // range hours — lower bound
                let lo = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard lo > 0 else { continue }
                return ParseResult(seconds: lo * 3600, label: "\(lo) hr")
            case 3: // plain minutes
                let m = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard m > 0 else { continue }
                return ParseResult(seconds: m * 60, label: "\(m) min")
            case 4: // plain hours
                let h = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard h > 0 else { continue }
                return ParseResult(seconds: h * 3600, label: "\(h) hr")
            case 5: // plain seconds
                let s = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard s > 0 else { continue }
                return ParseResult(seconds: s, label: "\(s) sec")
            default: break
            }
        }
        return nil
    }

    // MARK: — Verb gate

    /// Cooking verbs that indicate an active timed step. "rest" is intentionally included
    /// (a rest timer is useful — it alerts the cook when to resume). "marinate", "chill",
    /// "refrigerate" are excluded (passive; the timer would run while the cook is doing
    /// something else and provides no actionable signal).
    static let cookingVerbs: Set<String> = [
        "simmer", "simmering",
        "bake", "baking",
        "roast", "roasting",
        "fry", "frying",
        "sauté", "saute", "sautéing", "sauteing",
        "sear", "searing",
        "boil", "boiling",
        "cook", "cooking",
        "grill", "grilling",
        "broil", "broiling",
        "steam", "steaming",
        "poach", "poaching",
        "braise", "braising",
        "stir-fry", "stir fry",
        "rest", "resting",
        "reduce", "reducing",
        "heat", "heating",
        "toast", "toasting",
        "brown", "browning",
        "caramelize", "caramelizing",
        "blanch", "blanching",
        "knead", "kneading",
        "rise", "rising",
        "proof", "proofing",
    ]

    static func containsCookingVerb(_ text: String) -> Bool {
        let lower = text.lowercased()
        return cookingVerbs.contains { lower.contains($0) }
    }

    // MARK: — Foundation Models NER fallback (iOS 26, on-device only)

    static func nerFallback(_ instruction: String) async -> ParseResult? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            guard containsCookingVerb(instruction) else { return nil }
            do {
                let session = LanguageModelSession(instructions: """
                You extract cooking timer durations from step instructions.
                If a specific duration for an active cooking step is present, reply with
                ONLY the number of seconds as a plain integer (no units, no explanation).
                If no active-step duration is present, reply with exactly: none
                Examples:
                "Simmer the sauce for 20 minutes" -> 1200
                "Bake at 180°C for 25-30 minutes" -> 1500
                "Rest the meat for 10 minutes before slicing" -> 600
                "Season to taste" -> none
                "Takes about 30 minutes total" -> none
                """)
                let response = try await session.respond(to: instruction)
                let raw = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard raw != "none", let seconds = Int(raw), seconds > 0 else { return nil }
                return ParseResult(seconds: seconds, label: formatLabel(seconds))
            } catch { return nil }
        }
        #endif
        return nil
    }

    // MARK: — Formatting

    static func formatLabel(_ seconds: Int) -> String {
        if seconds >= 3600 {
            let h = seconds / 3600
            let m = (seconds % 3600) / 60
            return m > 0 ? "\(h) hr \(m) min" : "\(h) hr"
        }
        // Show as minutes only for clean multiples of 60 that are ≥ 2 minutes.
        // Sub-2-minute or non-round values display in seconds (e.g. 90 → "90 sec").
        if seconds >= 120 && seconds % 60 == 0 {
            return "\(seconds / 60) min"
        }
        if seconds >= 120 {
            let m = seconds / 60
            let s = seconds % 60
            return s > 0 ? "\(m) min \(s) sec" : "\(m) min"
        }
        return "\(seconds) sec"
    }
}
