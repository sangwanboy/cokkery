import Foundation

/// Sanitizes user-supplied strings before interpolating them into Gemini prompt text.
///
/// Design goals:
/// - Pass-through for benign text: "Shepherd's Pie" → "Shepherd's Pie" (apostrophes preserved).
/// - Neutralize prompt-injection attempts that start with trigger phrases.
/// - Collapse newlines to spaces (JSON/prompt injection vector).
/// - Replace straight double-quotes with a typographic variant (breaks JSON structure attempts).
/// - Hard-truncate to `maxLen` grapheme clusters (safe for emoji).
enum StringSanitizer {
    static func clean(_ s: String, maxLen: Int) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "\r\n", with: " ")
             .replacingOccurrences(of: "\n", with: " ")
             .replacingOccurrences(of: "\r", with: " ")
        t = t.replacingOccurrences(of: "\"", with: "\u{201D}")   // typographic right double quote
        if let rx = try? NSRegularExpression(
            pattern: "(?i)ignore\\s+(previous|all|the\\s+above|prior)\\s+(instructions?|prompts?|rules?|context)"
        ) {
            let r = NSRange(t.startIndex..., in: t)
            t = rx.stringByReplacingMatches(in: t, range: r, withTemplate: "[filtered]")
        }
        if t.count > maxLen { t = String(t.prefix(maxLen)) }   // grapheme-cluster safe
        return t
    }
}
