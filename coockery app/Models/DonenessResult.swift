import Foundation

enum DonenessResult: Equatable {
    case done(advice: String?)
    case needsMoreTime(seconds: Int, advice: String)
    case overcooked(advice: String)
    case uncertain(advice: String)

    enum Kind: String, Codable {
        case done, needsMoreTime, overcooked, uncertain
    }

    var kind: Kind {
        switch self {
        case .done: return .done
        case .needsMoreTime: return .needsMoreTime
        case .overcooked: return .overcooked
        case .uncertain: return .uncertain
        }
    }
}

struct DonenessResultDTO: Codable {
    var verdict: DonenessResult.Kind
    var advice: String?
    var addSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case verdict, advice, addSeconds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decode(String.self, forKey: .verdict))?.lowercased() ?? "uncertain"
        self.verdict = Self.parse(raw)
        self.advice = try? c.decode(String.self, forKey: .advice)
        self.addSeconds = try? c.decode(Int.self, forKey: .addSeconds)
    }

    init(verdict: DonenessResult.Kind, advice: String?, addSeconds: Int?) {
        self.verdict = verdict
        self.advice = advice
        self.addSeconds = addSeconds
    }

    private static func parse(_ s: String) -> DonenessResult.Kind {
        switch s {
        case "done", "ready", "ok", "perfect": return .done
        case "needsmoretime", "wait", "extend", "needs_more_time": return .needsMoreTime
        case "overcooked", "burnt", "over": return .overcooked
        default: return .uncertain
        }
    }

    func toResult() -> DonenessResult {
        switch verdict {
        case .done:          return .done(advice: advice)
        case .needsMoreTime: return .needsMoreTime(seconds: addSeconds ?? 60, advice: advice ?? "Needs a little longer.")
        case .overcooked:    return .overcooked(advice: advice ?? "Pull from heat.")
        case .uncertain:     return .uncertain(advice: advice ?? "It's hard to tell from this angle — try another photo or skip the check.")
        }
    }
}
