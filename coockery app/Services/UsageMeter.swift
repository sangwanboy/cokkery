import Foundation
import Observation

/// Tracks cumulative Gemini token usage — read straight from each response's
/// `usageMetadata` — and estimates spend. Persisted across launches in UserDefaults.
/// Mutated on the main actor (network callers `await` into it).
@MainActor
@Observable
final class UsageMeter {
    static let shared = UsageMeter()

    private(set) var inputTokens: Int
    private(set) var outputTokens: Int
    private(set) var requestCount: Int
    /// Per-model token subtotals, keyed by `GeminiModel.rawValue`.
    private(set) var perModel: [String: ModelTotals]

    struct ModelTotals: Codable, Equatable {
        var input: Int = 0
        var output: Int = 0
    }

    var totalTokens: Int { inputTokens + outputTokens }

    // MARK: - Pricing (USD per 1,000,000 tokens)
    //
    // ⚠️ EDITABLE ESTIMATES. These are placeholders, not official quotes — set them to
    // your actual Vertex AI rates for the two models so the figure in Settings is real.
    struct Rate { let input: Double; let output: Double }
    static let rates: [String: Rate] = [
        GeminiModel.flashLite.rawValue:  Rate(input: 0.10, output: 0.40),
        GeminiModel.flashImage.rawValue: Rate(input: 0.30, output: 2.50),
    ]
    static let fallbackRate = Rate(input: 0.15, output: 0.60)

    /// Estimated total spend in USD across all recorded usage.
    var estimatedCostUSD: Double {
        perModel.reduce(0) { acc, entry in
            let r = Self.rates[entry.key] ?? Self.fallbackRate
            let inCost = Double(entry.value.input) / 1_000_000 * r.input
            let outCost = Double(entry.value.output) / 1_000_000 * r.output
            return acc + inCost + outCost
        }
    }

    // MARK: - Recording

    /// Add one response's usage. No-op if usage is absent or empty.
    func record(model: String, usage: GeminiResponse.Usage?) {
        guard let usage else { return }
        let inTok = usage.promptTokenCount ?? 0
        // candidatesTokenCount is the output; if absent, derive from the total.
        let outTok = usage.candidatesTokenCount ?? max(0, (usage.totalTokenCount ?? 0) - inTok)
        guard inTok > 0 || outTok > 0 else { return }
        inputTokens += inTok
        outputTokens += outTok
        requestCount += 1
        var totals = perModel[model] ?? ModelTotals()
        totals.input += inTok
        totals.output += outTok
        perModel[model] = totals
        persist()
    }

    func reset() {
        inputTokens = 0
        outputTokens = 0
        requestCount = 0
        perModel = [:]
        persist()
    }

    // MARK: - Persistence

    private let store = UserDefaults.standard
    private enum Key {
        static let input = "usage.inputTokens"
        static let output = "usage.outputTokens"
        static let count = "usage.requestCount"
        static let perModel = "usage.perModel"
    }

    private init() {
        inputTokens = store.integer(forKey: Key.input)
        outputTokens = store.integer(forKey: Key.output)
        requestCount = store.integer(forKey: Key.count)
        if let data = store.data(forKey: Key.perModel),
           let decoded = try? JSONDecoder().decode([String: ModelTotals].self, from: data) {
            perModel = decoded
        } else {
            perModel = [:]
        }
    }

    private func persist() {
        store.set(inputTokens, forKey: Key.input)
        store.set(outputTokens, forKey: Key.output)
        store.set(requestCount, forKey: Key.count)
        if let data = try? JSONEncoder().encode(perModel) {
            store.set(data, forKey: Key.perModel)
        }
    }
}
