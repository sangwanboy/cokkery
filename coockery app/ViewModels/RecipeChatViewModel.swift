import Foundation
import SwiftData
import Observation

/// Drives the `RecipeChatView` — keeps the conversation, fires Gemini calls, and kicks off
/// hero-image generation via the shared `RecipeImageService`.
@MainActor
@Observable
final class RecipeChatViewModel {
    var messages: [RecipeChatMessage] = []
    var isReplying: Bool = false
    /// True while the most recent agent reply's hero images are still generating. The chat
    /// view consults this (in addition to `isReplying`) to gate the send button — sending
    /// another turn while a batch of image gens is in flight piles onto Vertex's ~1 RPS
    /// cap and produces 429s for the new batch.
    var isGeneratingImages: Bool = false
    /// Last user text we sent — captured so the error-bubble "Retry" pill can re-send it
    /// without forcing the user to retype.
    private(set) var lastUserText: String? = nil
    /// Last user image we sent — captured so retry can re-attach it.
    private(set) var lastUserImage: Data? = nil

    private let env: AppEnvironment
    private let chatContext: RecipeChatContext
    private let modelContext: ModelContext

    /// Cap on history turns sent to Gemini. Older turns are dropped from the wire payload
    /// (still visible to the user in the scroll log). 8 = 4 user + 4 assistant pairs.
    private let historyWindow: Int = 8

    init(
        env: AppEnvironment,
        modelContext: ModelContext,
        startingFromDish dish: String
    ) {
        self.env = env
        self.modelContext = modelContext
        self.chatContext = .forDish(dish)
        let userTurn = RecipeChatMessage(role: .user, text: "I want to cook \(dish).")
        self.messages = [userTurn]
        Task { await self.requestInitialReply(useDishOneShot: dish, useIngredients: nil) }
    }

    init(
        env: AppEnvironment,
        modelContext: ModelContext,
        startingFromIngredients ingredients: [IngredientDTO]
    ) {
        self.env = env
        self.modelContext = modelContext
        self.chatContext = .forIngredients(ingredients)
        let names = ingredients.map(\.name).joined(separator: ", ")
        let userTurn = RecipeChatMessage(role: .user, text: "Here's what I have: \(names). What can I make?")
        self.messages = [userTurn]
        Task { await self.requestInitialReply(useDishOneShot: nil, useIngredients: ingredients) }
    }

    init(env: AppEnvironment, modelContext: ModelContext) {
        self.env = env
        self.modelContext = modelContext
        self.chatContext = .openEnded
        let welcome = RecipeChatMessage(
            role: .assistant,
            text: "Hey — what are you in the mood for? I can riff on a dish or work with whatever you've got.",
            isOpener: true
        )
        self.messages = [welcome]
    }

    // MARK: - Public surface

    /// User typed and submitted a message. Appends the bubble and fires `recipeChat`.
    /// `imageJPEG` is optional — when set, the photo is attached to the user turn and
    /// included in the multimodal Gemini call.
    func send(_ text: String, imageJPEG: Data? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Allow image-only sends (no text), but block fully empty + no-image sends.
        guard !isReplying, !(trimmed.isEmpty && imageJPEG == nil) else { return }
        lastUserText = trimmed
        lastUserImage = imageJPEG
        messages.append(RecipeChatMessage(role: .user, text: trimmed, imageJPEG: imageJPEG))
        Task { await self.requestChatReply() }
    }

    /// Re-fire the last user turn after an error. Removes the trailing error bubble first.
    func retryLast() {
        guard !isReplying, lastUserText != nil || lastUserImage != nil else { return }
        if let trailing = messages.last, trailing.isError {
            messages.removeLast()
        }
        // Keep the original user message in place; just re-call the chat endpoint.
        Task { await self.requestChatReply() }
    }

    // MARK: - Internals

    /// Pantry items passed in from RecipeChatView before the initial call.
    /// Used to build the pantry clause in contextIfReady().
    var pantryItems: [PantryItem] = []

    /// Builds a PromptContext from the SwiftData context (taste clause) and pantry items (pantry clause).
    /// Fetches all sessions and recipes from the injected modelContext inline.
    private func contextIfReady() -> PromptContext {
        let sessions = (try? modelContext.fetch(FetchDescriptor<CookingSession>())) ?? []
        let recipes = (try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
        let tasteClause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        let pantryClause = PantryService.shared.pantryClause(items: pantryItems)
        var planningClause: String? = nil
        if let todaysPlan = DinnerPlanStore.shared.todaysPlan {
            let safeName = StringSanitizer.clean(todaysPlan.recipeName, maxLen: 64)
            planningClause = "The user has already planned \(safeName) for tonight."
        } else if let tomorrowsPlan = DinnerPlanStore.shared.tomorrowsPlan {
            let safeName = StringSanitizer.clean(tomorrowsPlan.recipeName, maxLen: 64)
            planningClause = "The user has already planned \(safeName) for tomorrow night."
        }
        return PromptContext(tasteClause: tasteClause, pantryClause: pantryClause, planningClause: planningClause)
    }

    /// Turn 0 — call the proven one-shot endpoints (`suggestRecipesForDish` /
    /// `suggestRecipes`) directly. Avoids re-prompt-engineering the optimized prompt
    /// and gets the first cards on screen quickly. Subsequent turns use `recipeChat`.
    private func requestInitialReply(useDishOneShot dish: String?, useIngredients: [IngredientDTO]?) async {
        isReplying = true
        defer { isReplying = false }
        do {
            let recipes: [RecipeDTO]
            if let dish, !dish.isEmpty {
                recipes = try await env.apiClient.suggestRecipesForDish(dish)
            } else if let ingredients = useIngredients, !ingredients.isEmpty {
                let context = contextIfReady()
                recipes = try await env.apiClient.suggestRecipes(ingredients: ingredients, context: context)
            } else {
                recipes = []
            }
            let displays = recipes.map { RecipeDisplay(recipe: $0) }
            let replyText = displays.isEmpty
                ? "I couldn't find anything for that. Try a different angle?"
                : "Here are a few takes. Tap one to preview, or tell me how to refine."
            let reply = RecipeChatMessage(role: .assistant, text: replyText, recipes: displays)
            messages.append(reply)
            kickOffImageGen(for: displays)
        } catch {
            appendError(error)
        }
    }

    private func requestChatReply() async {
        isReplying = true
        defer { isReplying = false }
        do {
            let turns = historyForGemini()
            let reply = try await env.apiClient.recipeChat(history: turns, context: chatContext)
            let displays = reply.recipes.map { RecipeDisplay(recipe: $0) }
            let text = reply.reply.isEmpty
                ? (displays.isEmpty ? "Hmm, I'm not sure how to answer that." : "Here you go.")
                : reply.reply
            let msg = RecipeChatMessage(role: .assistant, text: text, recipes: displays)
            messages.append(msg)
            kickOffImageGen(for: displays)
        } catch {
            appendError(error)
        }
    }

    /// Enqueue image gen for a new batch of cards AND watch them to completion so
    /// `isGeneratingImages` flips back to false once every card has either landed an
    /// image or exhausted its retries (`display.imageFailed`).
    /// A 30s hard deadline prevents the flag from staying true indefinitely if the
    /// RecipeImageService's retry backoff schedule extends beyond the wait.
    private func kickOffImageGen(for displays: [RecipeDisplay]) {
        guard !displays.isEmpty else { return }
        isGeneratingImages = true
        RecipeImageService.shared.enqueueAll(displays, client: env.apiClient, context: modelContext)
        Task { @MainActor in
            // Poll every 300ms — cheap, only runs while a batch is in flight (~7-15s total
            // for 3-5 cards with the 1100ms global throttle).
            let deadline = Date.now.addingTimeInterval(30)
            while displays.contains(where: { $0.imageData == nil && !$0.imageFailed }) {
                if Date.now >= deadline {
                    // 30s hard cap — image gen is still in flight but we stop blocking the UI.
                    // The user can retry individual cards via the "Retry photo" pill.
                    self.imageGenTimedOut = true
                    break
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            self.isGeneratingImages = false
        }
    }

    /// Set when the image-gen poll loop exits via the 30s deadline rather than completion.
    /// Surfaced by the view as an inline "Photos still loading" note (see WP9 spec).
    private(set) var imageGenTimedOut: Bool = false

    /// Build the `ChatTurn` array for Gemini. Skips opener / error rows, summarizes
    /// recipe-bearing assistant turns to a single line so we don't re-send full JSON
    /// payloads, and caps the window. Only the **latest** user image is attached —
    /// matches the existing `ChatViewModel` convention to keep payload size bounded.
    private func historyForGemini() -> [ChatTurn] {
        let visible = messages.filter { !$0.isOpener && !$0.isError }
        let windowed = Array(visible.suffix(historyWindow))
        // Identify the most recent user turn so we only attach its image (older photos
        // are dropped from the wire payload — cost + context-window).
        let lastUserIndex = windowed.lastIndex(where: { $0.role == .user })
        return windowed.enumerated().map { (idx, msg) in
            switch msg.role {
            case .user:
                let image = (idx == lastUserIndex) ? msg.imageJPEG : nil
                let text = msg.text.isEmpty && image != nil
                    ? "Here's a photo. What do you see? What can I make?"
                    : msg.text
                return ChatTurn(role: .user, content: text, imageJPEG: image)
            case .assistant:
                if msg.recipes.isEmpty {
                    return ChatTurn(role: .assistant, content: msg.text)
                } else {
                    let names = msg.recipes.map { $0.recipe.name }.joined(separator: ", ")
                    let summary = "\(msg.text)\n[Suggested: \(names)]"
                    return ChatTurn(role: .assistant, content: summary)
                }
            }
        }
    }

    private func appendError(_ error: Error) {
        let detail: String
        if let api = error as? AIClientError {
            detail = api.errorDescription ?? error.localizedDescription
        } else {
            detail = error.localizedDescription
        }
        print("⚠️ recipeChat failed: \(detail)")
        let msg = RecipeChatMessage(
            role: .assistant,
            text: detail,
            isError: true
        )
        messages.append(msg)
    }
}
