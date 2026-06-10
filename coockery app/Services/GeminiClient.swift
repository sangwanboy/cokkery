import Foundation

/// Gemini-on-Vertex-AI implementation of `AIClientProtocol`.
///
/// Uses two models on the `global` endpoint:
/// - `gemini-3.1-flash-image-preview` — recipe-suggestion JSON + hero dish image generation
/// - `gemini-3.1-flash-lite`          — ingredient detection, doneness check, streaming chat
final class GeminiClient: AIClientProtocol {
    private let auth: VertexAuth
    private let session: URLSession
    private let grounding: EpicureGrounding
    private let endpointHost = "aiplatform.googleapis.com"
    private let location = "global"

    @MainActor
    init(auth: VertexAuth? = nil, session: URLSession = .shared, grounding: EpicureGrounding = .shared) {
        // `auth` is @MainActor; annotating init @MainActor lets us reference VertexAuth.shared directly
        // without assumeIsolated. The class itself is NOT @MainActor so it can witness the synchronous
        // chatStream protocol requirement without a concurrency conformance error under Swift 6.
        self.auth = auth ?? VertexAuth.shared
        self.session = session
        self.grounding = grounding
    }

    // MARK: - Public surface

    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] {
        let system = """
        You are a food computer-vision assistant. Look at the photo and list the ingredients you can identify on the counter/cutting board. Return ONLY valid JSON, no prose, no markdown fences:
        {"ingredients": [{"name": "onion", "confidence": 0.94}, ...]}
        Lowercase names. Confidence 0-1. Limit to 12 most prominent. Don't double-count: count "basil" once even if multiple leaves are visible.
        """
        let req = GeminiRequest(
            systemInstruction: .init(role: nil, parts: [.text(system)]),
            contents: [.user(text: "List the ingredients you can clearly see.", imageJPEG: imageData)],
            generationConfig: GeminiGenerationConfig(maxOutputTokens: 1024, temperature: 0)
        )
        let resp = try await callNonStreaming(model: .flashLite, request: req)
        let text = resp.combinedText
        guard let jsonString = JSONExtract.firstBlock(in: text),
              let jsonData = jsonString.data(using: .utf8),
              let payload = try? JSONDecoder().decode(IngredientListPayload.self, from: jsonData) else {
            throw AIClientError.parsing("ingredient list — raw: \(text.prefix(140))")
        }
        return payload.ingredients.map { IngredientDTO(name: $0.name, confidence: $0.confidence ?? 0.7) }
    }

    func suggestRecipes(ingredients: [IngredientDTO], context: PromptContext = PromptContext()) async throws -> [RecipeDTO] {
        let names = ingredients.map { StringSanitizer.clean($0.name, maxLen: 64) }.joined(separator: ", ")
        let equipmentClause = EquipmentPreferences.currentPromptDescription().map {
            "The user can cook with: \($0). Do NOT suggest recipes that require equipment they don't have."
        } ?? ""
        let pairingClause = grounding.facts(forIngredients: ingredients.map(\.name))
        let tasteContext = context.tasteClause.map { "\($0) " } ?? ""
        let pantryContext = context.pantryClause.map { "\($0) " } ?? ""
        let planningContext = context.planningClause.map { "\($0) " } ?? ""
        let system = """
        You are a cooking assistant. Given a list of ingredients the user has on hand, suggest 3 to 5 realistic recipes they can make right now (allowing 2-4 missing pantry items). \(equipmentClause) \(pairingClause) \(tasteContext)\(pantryContext)\(planningContext)Return ONLY valid JSON in this exact shape, no prose, no markdown fences:

        {
          "ingredients": ["onion", "tomato"],
          "recipes": [
            {
              "name": "Tomato Pasta",
              "description": "A quick weeknight pasta",
              "totalMinutes": 25,
              "difficulty": "easy",
              "matchedIngredients": ["onion", "tomato"],
              "missingIngredients": ["pasta", "olive oil"],
              "steps": [
                {"order": 1, "instruction": "Bring a pot of salted water to a boil.", "label": "Boil water", "timerSeconds": 0, "requiresPhotoCheck": false, "donenessIndicators": null},
                {"order": 2, "instruction": "Cook pasta until al dente.", "label": "Cook pasta", "timerSeconds": 540, "requiresPhotoCheck": true, "donenessIndicators": "Slightly firm to the bite."}
              ]
            }
          ]
        }

        Rules:
        - 5 to 8 steps per recipe.
        - Use `timerSeconds > 0` for waiting steps (boil, simmer, bake, rest). Use 0 for prep.
        - Set `requiresPhotoCheck: true` only for steps where visual doneness matters (searing, baking, frying).
        - Difficulty is "easy", "medium", or "hard".
        - Step instructions: one or two short sentences (~120 chars), warm and direct.
        """
        let req = GeminiRequest(
            systemInstruction: .init(role: nil, parts: [.text(system)]),
            contents: [.user("Ingredients available: \(names). Suggest recipes.")],
            generationConfig: GeminiGenerationConfig(maxOutputTokens: 8192, temperature: 0.4)
        )
        let resp = try await callNonStreaming(model: .flashImage, request: req)
        let text = resp.combinedText
        guard let jsonString = JSONExtract.firstBlock(in: text),
              let jsonData = jsonString.data(using: .utf8) else {
            throw AIClientError.parsing("recipe list (no JSON found in: \(text.prefix(140)))")
        }
        do {
            return try JSONDecoder().decode(RecipeListPayload.self, from: jsonData).recipes
        } catch {
            throw AIClientError.parsing("recipe list: \(error.localizedDescription)")
        }
    }

    func suggestRecipesForDish(_ dishName: String) async throws -> [RecipeDTO] {
        let safeDish = StringSanitizer.clean(dishName, maxLen: 256)
        let equipmentClause = EquipmentPreferences.currentPromptDescription().map {
            "The user can cook with: \($0). Do NOT suggest recipes that require equipment they don't have."
        } ?? ""
        let pairingClause = grounding.facts(forDish: safeDish)
        let system = """
        You are a cooking assistant. The user wants to cook a specific dish: "\(safeDish)". Suggest 3 to 5 realistic interpretations of this dish at varying complexity (e.g., classic, quick weeknight, vegetarian, restaurant-style). \(equipmentClause) \(pairingClause) Return ONLY valid JSON in this exact shape, no prose, no markdown fences:

        {
          "ingredients": [],
          "recipes": [
            {
              "name": "Classic Carbonara",
              "description": "Roman-style with guanciale, pecorino, and egg",
              "totalMinutes": 25,
              "difficulty": "medium",
              "matchedIngredients": [],
              "missingIngredients": ["spaghetti", "guanciale", "pecorino", "egg yolks"],
              "steps": [
                {"order": 1, "instruction": "Bring a pot of salted water to a boil.", "label": "Boil water", "timerSeconds": 0, "requiresPhotoCheck": false, "donenessIndicators": null},
                {"order": 2, "instruction": "Cook spaghetti until al dente.", "label": "Cook pasta", "timerSeconds": 540, "requiresPhotoCheck": true, "donenessIndicators": "Slightly firm to the bite."}
              ]
            }
          ]
        }

        Rules:
        - Tailor every recipe to "\(safeDish)" — different angles on the same dish, not unrelated alternatives.
        - 5 to 8 steps per recipe.
        - Use `timerSeconds > 0` for waiting steps (boil, simmer, bake, rest). Use 0 for prep.
        - Set `requiresPhotoCheck: true` only for steps where visual doneness matters (searing, baking, frying).
        - Difficulty is "easy", "medium", or "hard".
        - Step instructions: one or two short sentences (~120 chars), warm and direct.
        - `matchedIngredients` is empty (the user didn't share their pantry); list everything they'd need under `missingIngredients`.
        """
        let req = GeminiRequest(
            systemInstruction: .init(role: nil, parts: [.text(system)]),
            contents: [.user("I want to cook: \(safeDish). Suggest recipes.")],
            generationConfig: GeminiGenerationConfig(maxOutputTokens: 8192, temperature: 0.5)
        )
        let resp = try await callNonStreaming(model: .flashImage, request: req)
        let text = resp.combinedText
        guard let jsonString = JSONExtract.firstBlock(in: text),
              let jsonData = jsonString.data(using: .utf8) else {
            throw AIClientError.parsing("recipe list for dish (no JSON found in: \(text.prefix(140)))")
        }
        do {
            return try JSONDecoder().decode(RecipeListPayload.self, from: jsonData).recipes
        } catch {
            throw AIClientError.parsing("recipe list for dish: \(error.localizedDescription)")
        }
    }

    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply {
        let equipmentClause = EquipmentPreferences.currentPromptDescription().map {
            "The user can cook with: \($0). Do NOT suggest recipes that require equipment they don't have."
        } ?? ""

        // Persistent anchor — restated every turn so the model never forgets the opener
        // even after history windowing drops older messages.
        let anchor: String
        if let dish = context.dish, !dish.isEmpty {
            let safeDish = StringSanitizer.clean(dish, maxLen: 256)
            anchor = "The user originally asked for a dish: \"\(safeDish)\". Variations should remain interpretations of this dish unless the user explicitly pivots to something else."
        } else if !context.ingredients.isEmpty {
            let names = context.ingredients.map { StringSanitizer.clean($0.name, maxLen: 64) }.joined(separator: ", ")
            anchor = "The user has these ingredients on hand: \(names). Prefer recipes that use what they have (2-4 missing pantry items are fine)."
        } else {
            anchor = "The user is exploring — no specific dish or ingredient list yet. Help them decide what to cook."
        }

        // Ingredient list is the reliable grounding signal; fall back to the dish noun.
        let pairingClause: String = {
            if !context.ingredients.isEmpty {
                let s = grounding.facts(forIngredients: context.ingredients.map(\.name))
                if !s.isEmpty { return s }
            }
            if let dish = context.dish, !dish.isEmpty {
                return grounding.facts(forDish: StringSanitizer.clean(dish, maxLen: 256))
            }
            return ""
        }()

        let system = """
        You are a warm, practical chef helping the user choose a dish via a chat conversation. \(equipmentClause)

        \(anchor)

        \(pairingClause)

        Return ONLY valid JSON in this exact shape, no prose, no markdown fences:

        {
          "reply": "<one or two short sentences, ≤60 words, warm and direct>",
          "recipes": [
            {
              "name": "Classic Carbonara",
              "description": "Roman-style with guanciale, pecorino, and egg",
              "totalMinutes": 25,
              "difficulty": "medium",
              "matchedIngredients": [],
              "missingIngredients": ["spaghetti", "guanciale", "pecorino", "egg yolks"],
              "steps": [
                {"order": 1, "instruction": "Bring a pot of salted water to a boil.", "label": "Boil water", "timerSeconds": 0, "requiresPhotoCheck": false, "donenessIndicators": null},
                {"order": 2, "instruction": "Cook spaghetti until al dente.", "label": "Cook pasta", "timerSeconds": 540, "requiresPhotoCheck": true, "donenessIndicators": "Slightly firm to the bite."}
              ]
            }
          ]
        }

        Rules for when to return recipes:
        - When the user asks for a dish, ideas, alternatives, refinements, or variations → return 3 to 5 fresh recipes.
        - When the user asks a follow-up question about a previously-suggested dish ("the carbonara", "the second one", "is sesame oil mandatory?") → return an empty `recipes` array and answer in `reply`.
        - When the user chats off-topic ("what's a roux?", "thanks") → return an empty `recipes` array.
        - Never repeat a recipe name you've already suggested in this conversation. Each new `recipes` batch must be a fresh set.

        Recipe rules (when present):
        - 5 to 8 steps per recipe.
        - Use `timerSeconds > 0` for waiting steps (boil, simmer, bake, rest). Use 0 for prep.
        - Set `requiresPhotoCheck: true` only for steps where visual doneness matters (searing, baking, frying).
        - Difficulty is "easy", "medium", or "hard".
        - Step instructions: one or two short sentences (~120 chars), warm and direct.
        - `matchedIngredients` lists items from the user's stated ingredients (if any) the recipe uses; everything else goes in `missingIngredients`.

        Tone: warm, practical, confident. Never use emoji.
        """

        let contents: [GeminiContent] = history.map { turn in
            switch turn.role {
            case .user:
                if let img = turn.imageJPEG {
                    return .user(text: turn.content, imageJPEG: img)
                }
                return .user(turn.content)
            case .assistant: return .model(turn.content)
            }
        }

        let req = GeminiRequest(
            systemInstruction: .init(role: nil, parts: [.text(system)]),
            contents: contents.isEmpty ? [.user("Suggest something.")] : contents,
            generationConfig: GeminiGenerationConfig(maxOutputTokens: 8192, temperature: 0.5)
        )
        let resp = try await callNonStreaming(model: .flashImage, request: req)
        let text = resp.combinedText
        guard let jsonString = JSONExtract.firstBlock(in: text),
              let jsonData = jsonString.data(using: .utf8) else {
            throw AIClientError.parsing("recipe chat (no JSON in: \(text.prefix(200)))")
        }
        do {
            let payload = try JSONDecoder().decode(RecipeChatReplyPayload.self, from: jsonData)
            return RecipeChatReply(reply: payload.reply, recipes: payload.recipes)
        } catch {
            throw AIClientError.parsing("recipe chat: \(error.localizedDescription)")
        }
    }

    func checkDoneness(imageData: Data, step: CookingStepDTO, recipeName: String) async throws -> DonenessResult {
        let safeRecipeName = StringSanitizer.clean(recipeName, maxLen: 256)
        let safeInstruction = StringSanitizer.clean(step.instruction, maxLen: 256)
        let safeIndicators = StringSanitizer.clean(
            step.donenessIndicators ?? "Use visual cues for proper doneness.",
            maxLen: 256
        )
        let system = """
        You are a doneness-check assistant. The user sends a photo of the food at the end of a cooking step. Decide if the food is done, needs more time, or is overcooked. Be honest about uncertainty.

        Recipe: \(safeRecipeName)
        Step: \(safeInstruction)
        Looking for: \(safeIndicators)

        Return ONLY JSON, no prose, no markdown fences:
        {"verdict": "done" | "needsMoreTime" | "overcooked" | "uncertain", "advice": "<one short sentence>", "addSeconds": <int — only if needsMoreTime>}
        """
        let req = GeminiRequest(
            systemInstruction: .init(role: nil, parts: [.text(system)]),
            contents: [.user(text: "Check doneness for this step.", imageJPEG: imageData)],
            generationConfig: GeminiGenerationConfig(maxOutputTokens: 400, temperature: 0)
        )
        let resp = try await callNonStreaming(model: .flashLite, request: req)
        let text = resp.combinedText
        guard let jsonString = JSONExtract.firstBlock(in: text),
              let jsonData = jsonString.data(using: .utf8),
              let dto = try? JSONDecoder().decode(DonenessResultDTO.self, from: jsonData) else {
            throw AIClientError.parsing("doneness verdict — raw: \(text.prefix(140))")
        }
        return dto.toResult()
    }

    func chatStream(messages turns: [ChatTurn], recipeName: String, step: CookingStepDTO, totalSteps: Int) -> AsyncThrowingStream<String, Error> {
        let safeRecipeName = StringSanitizer.clean(recipeName, maxLen: 256)
        let safeInstruction = StringSanitizer.clean(step.instruction, maxLen: 256)
        let system = """
        You are helping the user cook \(safeRecipeName). They are currently on step \(step.order): "\(safeInstruction)". The recipe has \(totalSteps) total steps. Keep responses under 60 words unless they ask for detail. Be warm, practical, and confident. Never use emoji.
        """
        let contents: [GeminiContent] = turns.map { turn in
            switch turn.role {
            case .user:
                if let img = turn.imageJPEG {
                    let text = turn.content.isEmpty
                        ? "Here's a photo from this step — what do you see and what should I do?"
                        : turn.content
                    return .user(text: text, imageJPEG: img)
                }
                return .user(turn.content)
            case .assistant: return .model(turn.content)
            }
        }
        let req = GeminiRequest(
            systemInstruction: .init(role: nil, parts: [.text(system)]),
            contents: contents,
            generationConfig: GeminiGenerationConfig(maxOutputTokens: 600, temperature: 0.4)
        )
        let model = GeminiModel.flashLite

        return AsyncThrowingStream<String, Error> { continuation in
            Task {
                do {
                    let urlReq = try await self.makeRequest(model: model, body: req, streaming: true)
                    let (bytes, response) = try await self.session.bytes(for: urlReq)
                    guard let http = response as? HTTPURLResponse else {
                        throw AIClientError.invalidResponse
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        var body = ""
                        for try await line in bytes.lines { body += line; if body.count > 800 { break } }
                        continuation.finish(throwing: AIClientError.httpError(status: http.statusCode, body: body))
                        return
                    }
                    var streamUsage: GeminiResponse.Usage?
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let payload = String(line.dropFirst("data: ".count))
                        if payload == "[DONE]" { break }
                        if let u = GeminiSSE.usage(fromDataLine: payload) { streamUsage = u }
                        if let delta = GeminiSSE.textDelta(fromDataLine: payload) {
                            continuation.yield(delta)
                        }
                    }
                    await UsageMeter.shared.record(model: model.rawValue, usage: streamUsage)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    func generateDishImage(recipe: RecipeDTO) async throws -> Data {
        let safeName = StringSanitizer.clean(recipe.name, maxLen: 256)
        let safeSummary = StringSanitizer.clean(recipe.summary, maxLen: 256)
        let prompt = """
        Photorealistic top-down food photo of the finished dish: "\(safeName)". \(safeSummary)
        Plated beautifully on a warm-toned ceramic plate. Soft natural daylight, slight overexposure, warm tones. \
        No text, no labels, no garnish that isn't natural to the dish.
        """
        let req = GeminiRequest(
            systemInstruction: nil,
            contents: [.user(prompt)],
            generationConfig: GeminiGenerationConfig(
                maxOutputTokens: 4096,
                temperature: 0.6,
                // Vertex Gemini image-preview REQUIRES both modalities even if we only want
                // the image bytes — the model always emits a paired TEXT description with
                // the IMAGE part. Passing only ["IMAGE"] returns HTTP 400 INVALID_ARGUMENT:
                // "responseModalities must include TEXT for this model."
                responseModalities: ["TEXT", "IMAGE"]
            )
        )
        let resp = try await callNonStreaming(model: .flashImage, request: req)
        guard let data = resp.firstImageData else {
            throw GeminiAPIError.missingImageInResponse
        }
        return data
    }

    // MARK: - Plumbing

    private func callNonStreaming(model: GeminiModel, request: GeminiRequest) async throws -> GeminiResponse {
        let urlReq = try await makeRequest(model: model, body: request, streaming: false)
        let (data, response) = try await session.data(for: urlReq)
        guard let http = response as? HTTPURLResponse else { throw AIClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let bodyStr = String(data: data, encoding: .utf8) ?? ""
            throw AIClientError.httpError(status: http.statusCode, body: bodyStr)
        }
        do {
            let decoded = try JSONDecoder().decode(GeminiResponse.self, from: data)
            await UsageMeter.shared.record(model: model.rawValue, usage: decoded.usageMetadata)
            return decoded
        } catch {
            let snippet = String(data: data, encoding: .utf8)?.prefix(200) ?? ""
            throw AIClientError.parsing("response decode: \(error.localizedDescription). raw: \(snippet)")
        }
    }

    private func makeRequest<T: Encodable>(model: GeminiModel, body: T, streaming: Bool) async throws -> URLRequest {
        let token = try await auth.accessToken()
        guard let projectID = await auth.projectID else {
            throw GeminiAPIError.noProjectID
        }
        let action = streaming ? "streamGenerateContent?alt=sse" : "generateContent"
        let urlString = "https://\(endpointHost)/v1beta1/projects/\(projectID)/locations/\(location)/publishers/google/models/\(model.rawValue):\(action)"
        guard let url = URL(string: urlString) else { throw AIClientError.invalidResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if streaming { req.setValue("text/event-stream", forHTTPHeaderField: "Accept") }
        let encoder = JSONEncoder()
        req.httpBody = try encoder.encode(body)
        return req
    }
}

// JSON utilities + DTOs live in GeminiAPISchema.swift.
