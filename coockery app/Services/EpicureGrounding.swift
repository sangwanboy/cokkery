import Foundation

/// Builds token-cheap, advisory "flavor-pairing notes" from the on-device Epicure
/// service and injects them into recipe-generation / chat prompts. Returns "" whenever
/// nothing useful resolves, so prompts are byte-identical to before on a miss.
struct EpicureGrounding {
    static let shared = EpicureGrounding(service: EpicurePairingService.shared)
    let service: EpicurePairingService?

    private let preamble = "Flavor-pairing notes (from an on-device ingredient-affinity model; advisory, not culinary law — favor what it supports, do not force what it omits):"
    private let coda = "Lean toward combinations consistent with these notes; treat unlisted pairings as neutral, not forbidden."

    /// Notes for a set of ingredients: relative pair ranking (within this query) +
    /// dominant flavor character + best-fit cuisine. Needs ≥ 2 resolvable ingredients.
    func facts(forIngredients raw: [String]) -> String {
        guard let svc = service else { return "" }
        let names = Array(raw.prefix(8))
        guard names.count >= 2 else { return "" }

        var pairs: [EpicurePairingService.Pairing] = []
        for i in 0..<names.count {
            for j in (i + 1)..<names.count {
                if let p = svc.pairingScore(names[i], names[j]) { pairs.append(p) }
            }
        }
        pairs.sort { $0.score > $1.score }
        let top = Array(pairs.prefix(3))

        let (flavors, cuisine) = svc.centroidFlavorAndCuisine(names)
        guard !top.isEmpty || !flavors.isEmpty else { return "" }

        var parts: [String] = []
        if !top.isEmpty {
            // Relative labels from THIS query's own spread (global percentiles saturate).
            let hi = top.first!.score
            let lo = top.last!.score
            let span = max(hi - lo, 0.0001)
            func label(_ i: Int, _ s: Float) -> String {
                if i == 0 { return "strongest pairing" }
                return (s - lo) / span > 0.5 ? "also strong" : "moderate"
            }
            let rendered = top.enumerated().map { i, p in
                "\(p.a) + \(p.b) (\(label(i, p.score)), \(String(format: "%.2f", p.score)))"
            }.joined(separator: ", ")
            parts.append("Pairings within this set, strongest first — \(rendered).")
        }
        if !flavors.isEmpty {
            let fl = flavors.map { $0.axis.replacingOccurrences(of: "cf_", with: "") }
                .joined(separator: ", ")
            parts.append("Dominant flavor character of the set: \(fl).")
        }
        if let c = cuisine {
            parts.append("Best-fit cuisine: \(c.axis.replacingOccurrences(of: "_", with: " ")).")
        }
        return "\(preamble) \(parts.joined(separator: " ")) \(coda)"
    }

    /// Notes for a dish name — emitted ONLY when the dish token genuinely resolves to
    /// an ingredient row (most dish names won't, and we never fabricate dish pairings).
    func facts(forDish dish: String) -> String {
        guard let svc = service, !dish.isEmpty, svc.resolve(dish) != nil else { return "" }
        let ns = svc.neighbors(dish, topK: 4)
        guard ns.count >= 2 else { return "" }
        let partners = ns.map { $0.name }.joined(separator: ", ")
        return "Flavor-pairing notes (on-device affinity model; advisory): ingredients that pair well with \(dish) include \(partners). Lean toward these where they fit; treat unlisted pairings as neutral."
    }
}
