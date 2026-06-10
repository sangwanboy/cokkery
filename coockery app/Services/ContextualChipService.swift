import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Generates 3 contextual action chips for the current cooking step.
/// Uses on-device Foundation Models to make chips step-specific ("Sear: check colour?",
/// "Pasta: test for al dente?"). Falls back to the static set when the model is unavailable.
final class ContextualChipService {
    static let shared = ContextualChipService()
    private init() {}

    static let fallback = ["Substitute?", "Why this step?", "Help!"]

    func chips(for step: CookingStepDTO) async -> [String] {
        let instruction = step.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { return Self.fallback }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            do {
                let session = LanguageModelSession(instructions: """
                You generate 3 short action-chip labels for a cooking chat drawer.
                Given one step instruction, output EXACTLY 3 lines, each a question or \
                short imperative ≤25 characters, relevant to what the cook might ask \
                about THIS specific step. No numbering, no bullets, no quotes.
                Examples for "Sear chicken skin-side down":
                Check the colour?
                Why no movement?
                Substitute oil?
                """)
                let response = try await session.respond(to: instruction)
                let lines = response.content
                    .split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .prefix(3)
                    .map { String($0.prefix(30)) }   // hard cap per chip
                if lines.count == 3 { return lines }
            } catch { }
        }
        #endif
        return Self.fallback
    }
}
