import Foundation
import SwiftData

/// Priority tiers for hero-image generation requests.
///
/// Higher priority values bypass or ignore the throttle queue:
/// - `.backfill` — background backfill of saved/historical recipes; respects full throttle.
/// - `.suggestions` — normal card generation in suggestions/chat; respects throttle.
/// - `.cookingActive` — the user is actively cooking; bypasses `nextStartAt` entirely.
enum ImageGenPriority: Int, Comparable {
    case backfill     = 0
    case suggestions  = 1
    case cookingActive = 2
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Global hero-image generator for `RecipeDisplay` cards.
///
/// Vertex's image-preview model is rate-limited at ~1 RPS per project, so firing
/// requests in parallel burns through retries on HTTP 429. This service serializes
/// starts with a 700ms gap and dedups in-flight requests by `RecipeDisplay.id` so
/// the same card surfaced in two places never fires twice.
///
/// Lifted from `HomeView.generateImage` so the chat view (which produces many card
/// batches per session) can share the throttle with the original suggestions path.
@MainActor
final class RecipeImageService {
    static let shared = RecipeImageService()

    /// Spacing between request starts. 1100ms = ~0.9 RPS, leaves comfortable headroom
    /// under Vertex's nominal 1 RPS cap. Was 700ms when this was the only image-gen
    /// caller — but with `HeroImageBackfillService` and `CompletionView` independently
    /// hitting the same model, the previous gap led to bursty 429s.
    private let startGapMs: Int = 1100

    /// Max auto-retries before surfacing failure to the card UI.
    private let maxAttempts: Int = 5

    /// Generic backoff schedule: 1.5s → 3s → 6s → 12s → 24s. Used for transient errors
    /// that aren't quota-related (timeouts, connection blips).
    private let backoffMsByAttempt: [Int] = [1_500, 3_000, 6_000, 12_000, 24_000]

    /// Rate-limit-specific backoff: 8s → 16s → 32s → 64s → 128s. When Vertex returns
    /// 429 it's signalling "wait significantly longer" — retrying in 1.5s almost
    /// always 429s again and burns one of our 5 attempts for nothing.
    private let rateLimitBackoffMsByAttempt: [Int] = [8_000, 16_000, 32_000, 64_000, 128_000]

    /// Visible to the test target (`@testable import`) for behavioral assertions.
    /// Must not be mutated outside this class.
    internal private(set) var inFlight: Set<UUID> = []
    internal private(set) var nextStartAt: Date = .distantPast

    private init() {}

    /// Enqueue hero-image generation for a single `RecipeDisplay`. Returns immediately;
    /// the throttle + retries run in a detached `@MainActor Task`. Repeated calls for
    /// the same `display.id` are coalesced (no-op while one is in flight).
    ///
    /// Throttle-advancement fix: `nextStartAt` is only advanced when the ID is *not*
    /// already in flight. Previously the guard fired after the advancement, so a coalesced
    /// call for an already-in-flight ID burned throttle budget without firing a request.
    ///
    /// Priority tiers: `.cookingActive` bypasses `nextStartAt` entirely so cooking-active
    /// requests are never queued behind a backfill burst.
    func enqueue(
        for display: RecipeDisplay,
        client: AIClientProtocol,
        context: ModelContext,
        priority: ImageGenPriority = .suggestions
    ) {
        guard !inFlight.contains(display.id) else { return }   // dedup — checked BEFORE advancing throttle
        guard display.imageData == nil else { return }
        inFlight.insert(display.id)

        let now = Date()
        // For cooking-active priority: fire immediately without touching nextStartAt so
        // the backfill/suggestions queue clock is not disturbed.
        let startAt: Date
        if priority == .cookingActive {
            startAt = now   // bypass queue entirely
        } else {
            startAt = max(now, nextStartAt)
            nextStartAt = startAt.addingTimeInterval(TimeInterval(startGapMs) / 1000.0)
        }
        let delayMs = Int((startAt.timeIntervalSince(now) * 1000).rounded())

        Task { @MainActor in
            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            await self.run(display: display, client: client, context: context, attempt: 1)
            self.inFlight.remove(display.id)
        }
    }

    /// Bulk variant — kicks off requests for any displays that have no image yet.
    func enqueueAll(
        _ displays: [RecipeDisplay],
        client: AIClientProtocol,
        context: ModelContext,
        priority: ImageGenPriority = .suggestions
    ) {
        for display in displays {
            enqueue(for: display, client: client, context: context, priority: priority)
        }
    }

    /// Manual retry path — called from the "Retry photo" pill on a failed card.
    /// Resets failed state and starts fresh from attempt 1, bypassing the dedup guard.
    func retry(
        for display: RecipeDisplay,
        client: AIClientProtocol,
        context: ModelContext
    ) {
        inFlight.insert(display.id)
        Task { @MainActor in
            await self.run(display: display, client: client, context: context, attempt: 1)
            self.inFlight.remove(display.id)
        }
    }

    private func run(
        display: RecipeDisplay,
        client: AIClientProtocol,
        context: ModelContext,
        attempt: Int
    ) async {
        display.imageFailed = false
        do {
            let data = try await client.generateDishImage(recipe: display.recipe)
            display.imageData = data
            // Back-write to any persisted Recipe with this ID (closes the race where the
            // user starts cooking before the image lands — see HomeView Phase 8 comment
            // in AGENTS_LOG for the original rationale).
            let recipeID = display.recipe.id
            let descriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == recipeID })
            if let existing = try? context.fetch(descriptor).first,
               existing.heroImageData == nil {
                existing.heroImageData = data
                save(context)
            }
        } catch {
            let detail: String
            let isRateLimit: Bool
            if case let AIClientError.httpError(status, body) = error {
                detail = "HTTP \(status): \(body.prefix(400))"
                isRateLimit = (status == 429)
            } else {
                detail = error.localizedDescription
                isRateLimit = false
            }
            print("⚠️ generateDishImage failed for '\(display.recipe.name)' (attempt \(attempt)/\(maxAttempts))\(isRateLimit ? " [429]" : ""): \(detail)")
            display.lastErrorMessage = detail
            if attempt < maxAttempts {
                // Rate-limit responses need much longer waits than transient network errors.
                // A 1.5s retry after a 429 almost always 429s again and wastes an attempt.
                let curve = isRateLimit ? rateLimitBackoffMsByAttempt : backoffMsByAttempt
                let delayMs = curve[min(attempt - 1, curve.count - 1)]
                try? await Task.sleep(for: .milliseconds(delayMs))
                await run(display: display, client: client, context: context, attempt: attempt + 1)
            } else {
                display.imageFailed = true
            }
        }
    }
}
