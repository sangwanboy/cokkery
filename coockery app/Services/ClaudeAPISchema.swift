import Foundation

enum ClaudeModel: String {
    case opusVision  = "claude-opus-4-7"
    case sonnetText  = "claude-sonnet-4-6"
}

// MARK: - Request types

struct ClaudeMessagesRequest: Encodable {
    let model: String
    let maxTokens: Int
    let system: String?
    let messages: [Message]
    let stream: Bool?

    enum CodingKeys: String, CodingKey {
        case model
        case maxTokens = "max_tokens"
        case system, messages, stream
    }

    struct Message: Encodable {
        let role: String
        let content: [ContentBlock]
    }

    enum ContentBlock: Encodable {
        case text(String)
        case image(mediaType: String, base64: String)

        enum CodingKeys: String, CodingKey {
            case type, text, source
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .text(let t):
                try c.encode("text", forKey: .type)
                try c.encode(t, forKey: .text)
            case .image(let media, let b64):
                try c.encode("image", forKey: .type)
                var src = c.nestedContainer(keyedBy: ImageSourceKeys.self, forKey: .source)
                try src.encode("base64", forKey: .type)
                try src.encode(media, forKey: .mediaType)
                try src.encode(b64, forKey: .data)
            }
        }

        enum ImageSourceKeys: String, CodingKey {
            case type
            case mediaType = "media_type"
            case data
        }
    }
}

// MARK: - Non-streaming response

struct ClaudeMessagesResponse: Decodable {
    let content: [Block]

    struct Block: Decodable {
        let type: String
        let text: String?
    }

    var combinedText: String {
        content.compactMap { $0.text }.joined()
    }
}

// MARK: - SSE event parsing

enum ClaudeStreamEvent {
    case textDelta(String)
    case messageStart
    case messageStop
    case error(String)
    case ping
    case ignored
}

enum ClaudeSSEParser {
    /// Parse a `data: {...}` payload (after the "data: " prefix is stripped).
    static func parse(dataLine: String) -> ClaudeStreamEvent {
        guard let data = dataLine.data(using: .utf8) else { return .ignored }
        struct EventPayload: Decodable {
            let type: String?
            struct Delta: Decodable {
                let type: String?
                let text: String?
            }
            let delta: Delta?
            struct ErrorBody: Decodable { let message: String? }
            let error: ErrorBody?
        }
        guard let p = try? JSONDecoder().decode(EventPayload.self, from: data) else {
            return .ignored
        }
        switch p.type {
        case "message_start": return .messageStart
        case "message_stop": return .messageStop
        case "content_block_delta":
            if p.delta?.type == "text_delta", let text = p.delta?.text {
                return .textDelta(text)
            }
            return .ignored
        case "ping":
            return .ping
        case "error":
            return .error(p.error?.message ?? "Stream error")
        default:
            return .ignored
        }
    }
}

// MARK: - Recipe JSON contract

struct RecipeListPayload: Decodable {
    let ingredients: [String]?
    let recipes: [RecipeDTO]

    /// Pulls JSON out of a possibly-prose-wrapped string (extracts the first {...} block).
    static func extractJSON(from text: String) -> String? {
        guard let start = text.firstIndex(of: "{") else { return nil }
        // Find the matching closing brace, ignoring braces inside strings.
        var depth = 0
        var inString = false
        var escape = false
        var i = start
        while i < text.endIndex {
            let c = text[i]
            if escape { escape = false }
            else if c == "\\" && inString { escape = true }
            else if c == "\"" { inString.toggle() }
            else if !inString {
                if c == "{" { depth += 1 }
                else if c == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(text[start...i])
                    }
                }
            }
            i = text.index(after: i)
        }
        return nil
    }
}

struct IngredientListPayload: Decodable {
    let ingredients: [Item]
    struct Item: Decodable {
        let name: String
        let confidence: Double?
    }
}
