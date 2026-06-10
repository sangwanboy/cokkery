import Foundation

enum GeminiModel: String {
    /// Recipe suggestions (text JSON) + hero dish image generation
    case flashImage = "gemini-3.1-flash-image-preview"
    /// Streaming chat + vision input (ingredient detection, doneness check)
    case flashLite  = "gemini-3.1-flash-lite"
}

enum GeminiAPIError: LocalizedError {
    case noServiceAccount
    case noProjectID
    case http(status: Int, body: String)
    case parsing(String)
    case missingImageInResponse

    var errorDescription: String? {
        switch self {
        case .noServiceAccount: return "Add your Vertex AI service account JSON in Profile."
        case .noProjectID: return "Service account JSON is missing project_id."
        case .http(let s, let body): return "Vertex AI \(s): \(body.prefix(160))"
        case .parsing(let m): return "Couldn't parse the AI response — \(m)"
        case .missingImageInResponse: return "Model didn't return an image."
        }
    }
}

// MARK: - Request shapes

struct GeminiContent: Encodable {
    var role: String?
    var parts: [GeminiPart]

    static func user(_ text: String) -> GeminiContent {
        .init(role: "user", parts: [.text(text)])
    }
    static func user(text: String, imageJPEG: Data) -> GeminiContent {
        .init(role: "user", parts: [.image(mediaType: "image/jpeg", base64: imageJPEG.base64EncodedString()),
                                    .text(text)])
    }
    static func user(text: String, imagePNG: Data) -> GeminiContent {
        .init(role: "user", parts: [.image(mediaType: "image/png", base64: imagePNG.base64EncodedString()),
                                    .text(text)])
    }
    static func model(_ text: String) -> GeminiContent {
        .init(role: "model", parts: [.text(text)])
    }
}

enum GeminiPart: Encodable {
    case text(String)
    case image(mediaType: String, base64: String)

    enum CodingKeys: String, CodingKey {
        case text, inlineData
    }
    enum InlineKeys: String, CodingKey {
        case mimeType
        case data
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let t):
            try c.encode(t, forKey: .text)
        case .image(let mt, let b64):
            var inline = c.nestedContainer(keyedBy: InlineKeys.self, forKey: .inlineData)
            try inline.encode(mt, forKey: .mimeType)
            try inline.encode(b64, forKey: .data)
        }
    }
}

struct GeminiGenerationConfig: Encodable {
    var maxOutputTokens: Int?
    var temperature: Double?
    var responseModalities: [String]?
    var responseMimeType: String?

    enum CodingKeys: String, CodingKey {
        case maxOutputTokens, temperature, responseModalities, responseMimeType
    }
}

struct GeminiRequest: Encodable {
    var systemInstruction: GeminiContent?
    var contents: [GeminiContent]
    var generationConfig: GeminiGenerationConfig?
}

// MARK: - Response shapes

struct GeminiResponse: Decodable {
    let candidates: [Candidate]?
    let usageMetadata: Usage?

    struct Candidate: Decodable {
        let content: Content?
        let finishReason: String?
    }
    struct Content: Decodable {
        let role: String?
        let parts: [Part]?
    }
    struct Part: Decodable {
        let text: String?
        let inlineData: InlineData?
        struct InlineData: Decodable {
            let mimeType: String
            let data: String
        }
    }
    struct Usage: Decodable {
        let promptTokenCount: Int?
        let candidatesTokenCount: Int?
        let totalTokenCount: Int?
    }

    /// Concatenated text across all parts of the first candidate.
    var combinedText: String {
        (candidates?.first?.content?.parts ?? []).compactMap { $0.text }.joined()
    }
    /// First decoded image, if any.
    var firstImageData: Data? {
        guard let parts = candidates?.first?.content?.parts else { return nil }
        for p in parts {
            if let d = p.inlineData, let bytes = Data(base64Encoded: d.data) {
                return bytes
            }
        }
        return nil
    }
}

// MARK: - SSE parsing (streaming)

enum GeminiSSE {
    /// Parse a `data: {...}` payload (after the "data: " prefix is stripped) and return any text delta.
    static func textDelta(fromDataLine line: String) -> String? {
        guard let data = line.data(using: .utf8),
              let resp = try? JSONDecoder().decode(GeminiResponse.self, from: data) else {
            return nil
        }
        let chunks = resp.candidates?.first?.content?.parts?.compactMap { $0.text } ?? []
        let joined = chunks.joined()
        return joined.isEmpty ? nil : joined
    }

    /// Parse a `data: {...}` payload and return its `usageMetadata` if present (Gemini
    /// sends token counts on the final streamed chunk).
    static func usage(fromDataLine line: String) -> GeminiResponse.Usage? {
        guard let data = line.data(using: .utf8),
              let resp = try? JSONDecoder().decode(GeminiResponse.self, from: data) else {
            return nil
        }
        return resp.usageMetadata
    }
}

// MARK: - Recipe / ingredient JSON contracts

/// Pull the first balanced `{...}` block out of a possibly-prose-wrapped string. Returns nil
/// if there is no `{` or no matching closing `}` at depth 0.
enum JSONExtract {
    static func firstBlock(in text: String) -> String? {
        guard let start = text.firstIndex(of: "{") else { return nil }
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
                    if depth == 0 { return String(text[start...i]) }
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

struct RecipeListPayload: Decodable {
    let recipes: [RecipeDTO]

    /// Convenience for tests: pull the first balanced JSON block from a possibly-prose-wrapped string.
    static func extractJSON(from text: String) -> String? { JSONExtract.firstBlock(in: text) }
}

/// Wire shape for the `recipeChat` envelope: `{ reply, recipes? }`. `recipes` defaults to
/// an empty array if the model omits the field or returns `null` — that's the canonical
/// signal for "text-only reply" (off-topic Q&A, follow-up about an existing card).
struct RecipeChatReplyPayload: Decodable {
    let reply: String
    let recipes: [RecipeDTO]

    enum CodingKeys: String, CodingKey {
        case reply, recipes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.reply = (try? c.decode(String.self, forKey: .reply)) ?? ""
        self.recipes = (try? c.decode([RecipeDTO].self, forKey: .recipes)) ?? []
    }
}
