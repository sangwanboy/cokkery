# Cokkery 2.0 — Phase 5 Hardening Spec

**Document date:** 2026-06-11  
**Roadmap ranks covered:** 19, 20, 21, 22, 23, 24 (plus parked dark-mode lows from WP9)  
**Author role:** Spec-writer (reads live code, produces implementation packages)  
**Companion:** `01-roadmap.md` (the authority on ordering and scope gates)

---

## How to read this document

Each package is self-contained. Within a package, "edit sites" are verified against the live
source files as they exist today (2026-06-11). Skeletons show the structural shape, not
finished code. "Out of scope" lists are hard stops — they exist to keep blast radius small.

Build rule: every package must leave `xcodebuild … build` ending in `BUILD SUCCEEDED` and the
full unit suite green before a commit is made. If either is red, restore the tree and commit
nothing.

---

## H1 — Hero-image observation + priority-tiered image queue (ranks 19 + 20)

### Why

`CompletionView.generateHeroIfNeeded` (line 137) does `try? await Task.sleep(for: .milliseconds(1200))` to "give the parallel image-gen task time to land its back-write." This is a polling anti-pattern: on fast connections the sleep is wasted latency; on slow connections it falls through and fires a *second* Gemini image call, double-billing metered quota. The `onChange(of: existingModel?.heroImageData)` hook already exists on line 84 to pick up reactive updates — the fix is to extend that mechanism to *replace* the sleep entirely.

`RecipeImageService` (the single global throttle) has no priority concept. A 10-item Saved backfill (`HeroImageBackfillService`) schedules all 10 into `nextStartAt` in one burst, pushing the next-start window out by 11 seconds. If the user starts cooking while that backfill is in flight, the cooking-active image request (CompletionView) waits behind all 10 backfill requests. With pantry and planner now generating images for many more recipes, this is a real stall.

A second bug: the existing guard `guard !inFlight.contains(display.id) else { return }` at line 48 fires *before* `nextStartAt` is advanced — so the throttle window is advanced for every call whether or not it was already in flight. This means repeated calls for the same ID (e.g. a card re-appearing during scroll) waste throttle budget without firing a network request.

### Files to edit

| File | Change |
|---|---|
| `coockery app/Views/Completion/CompletionView.swift` | Replace `Task.sleep` with timeout-observation loop |
| `coockery app/Services/RecipeImageService.swift` | Add priority enum; split `enqueue` into tiered overload; fix throttle-advancement bug |

### Edit sites (verified against live code)

**CompletionView.swift — `generateHeroIfNeeded()` (lines 126–169)**

The `.onChange(of: existingModel?.heroImageData)` modifier at line 84 fires on the
`@MainActor` thread whenever SwiftData pushes a write from any `RecipeImageService` path.
The fix threads a `AsyncStream`/continuation from that `onChange` into the function body so
the function can `await` the reactive signal with a fallback timeout instead of sleeping.

Skeleton:

```swift
// CompletionView — state additions
@State private var heroDataContinuation: AsyncStream<Data>.Continuation?

// Replace the Task.sleep block in generateHeroIfNeeded():
private func generateHeroIfNeeded() async {
    if let cached = existingModel?.heroImageData {
        heroImageData = cached
        return
    }
    // Observe the reactive back-write signal with a 10s cap.
    // The onChange modifier below feeds this stream.
    let observed: Data? = await withTaskGroup(of: Data?.self) { group in
        group.addTask {
            await AsyncStream<Data> { continuation in
                self.heroDataContinuation = continuation
            }.first(where: { _ in true })
        }
        group.addTask {
            try? await Task.sleep(for: .seconds(10))
            return nil      // timeout arm
        }
        let result = await group.next()
        group.cancelAll()
        self.heroDataContinuation = nil
        return result ?? nil
    }
    if let data = observed {
        heroImageData = data
        return
    }
    // Timeout path: fire a fresh generation only if still nil.
    guard heroImageData == nil, !heroLoading else { return }
    heroLoading = true
    defer { heroLoading = false }
    // ... existing generation logic unchanged ...
}

// The onChange modifier (already at line 84) delivers data into the continuation:
.onChange(of: existingModel?.heroImageData) { _, newData in
    if let data = newData {
        heroDataContinuation?.yield(data)
        heroDataContinuation?.finish()
        if heroImageData == nil { heroImageData = data }
    }
}
```

Key constraint: `heroDataContinuation` is `@State` so it stays on the view's `@MainActor`
identity. The `AsyncStream` must be created on the main actor (it is, inside `generateHeroIfNeeded` which is called from `.task`). The continuation must be nilled after use to avoid a dangling reference across view reinitialisation.

**RecipeImageService.swift — priority tiers + throttle-advancement fix**

```swift
// New: Priority enum
enum ImageGenPriority: Int, Comparable {
    case backfill    = 0
    case suggestions = 1
    case cookingActive = 2
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

// Throttle fix: only advance nextStartAt when the ID is *not* already in flight
func enqueue(
    for display: RecipeDisplay,
    client: AIClientProtocol,
    context: ModelContext,
    priority: ImageGenPriority = .suggestions
) {
    guard !inFlight.contains(display.id) else { return }   // dedup — unchanged
    guard display.imageData == nil else { return }          // skip if already done
    inFlight.insert(display.id)

    // Throttle advancement — moved AFTER the dedup guard so a coalesced
    // call for an already-in-flight ID does not burn throttle budget.
    let now = Date()
    // For cooking-active priority: jump to the front of the queue by ignoring
    // any existing nextStartAt and firing immediately (or after any currently-
    // executing request finishes its 429 backoff minimum).
    let startAt: Date
    if priority == .cookingActive {
        startAt = now   // bypass queue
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
```

Call-site changes: `HeroImageBackfillService.enqueue(...)` passes `.backfill`; the existing
`HomeViewModel` / `RecipeChatViewModel` suggestion paths pass `.suggestions` (default, no
change at call sites). `CompletionView` (or any future cooking-active path) passes
`.cookingActive`.

The cooking-active priority bypass fires immediately without touching `nextStartAt`, so it
does not advance the backfill queue's clock. This is the "priority-tiered" guarantee the
roadmap asks for without a full priority-queue rewrite.

### Test list

New test file: `coockery appTests/RecipeImageServiceTests.swift`

All tests use a local stub — no real waits over 1s.

```swift
// Local stub — private to this test file
@MainActor
final class InstantImageClient: AIClientProtocol { ... }
```

Tests:

1. `testBackfillDoesNotAdvanceThrottleForAlreadyInFlightID` — enqueue same display twice; assert `nextStartAt` only advances once.
2. `testCookingActivePriorityIgnoresNextStartAt` — seed `nextStartAt` 30s into the future; enqueue `.cookingActive`; assert the task fires without the 30s delay (use a very short task sleep mock).
3. `testSuggestionsRespectThrottleGap` — enqueue 3 `.suggestions`; assert each successive start time is ≥ `startGapMs` after the previous.
4. `testDeduplicationBlocksSecondEnqueue` — enqueue display A, then enqueue A again before the first finishes; assert `generateDishImage` is called exactly once.
5. `testHeroObservationReplacesSlowBackwrite` — in a `ModelContainer(inMemory: true)`, set `existingModel.heroImageData` after 200ms; assert `CompletionView.heroImageData` is non-nil before the 10s cap and that the generation path was never reached (i.e., `generateDishImage` call count = 0).
6. `testHeroTimeoutPathFiresGenerationWhenObservationNeverArrives` — set no back-write; assert generation is called exactly once after the 10s timeout.

### Out of scope

- Background operation queue rewrite beyond tiering.
- Changing the `startGapMs` or `maxAttempts` constants.
- Changing the backoff schedule curves.
- Image priority persistence across app restarts.

---

## H2 — PromptBuilder extraction (rank 21)

### Why

`GeminiClient.swift` has four recipe-generation methods (`suggestRecipes`, `suggestRecipesForDish`, `recipeChat`, `chatStream`) each assembling their own system prompt string inline. The schema JSON (the step shape with `timerSeconds`, `requiresPhotoCheck`, `donenessIndicators`) is copy-pasted verbatim in three of the four methods. The `equipmentClause`, `pairingClause`, `tasteContext`, `pantryContext`, and `planningContext` interpolations are each assembled with inconsistent spacing (e.g., `context.tasteClause.map { "\($0) " } ?? ""` adds a trailing space inline). `PromptContext` is a plain data carrier in `Services/PromptContext.swift`; `EquipmentPreferences.currentPromptDescription()` is called identically in three places.

The extraction is a behaviour-preserving refactor. `RecipeParsingTests` and `EpicureGroundingTests` are the proof of no regression — they run against the live Gemini API and parse real responses. If any prompt string changes byte-for-byte, the commit message must document why (whitespace normalisation only is acceptable).

### Files to edit

| File | Change |
|---|---|
| `coockery app/Services/GeminiClient.swift` | Replace inline clause assembly with `PromptBuilder` calls at each site |
| `coockery app/Services/PromptBuilder.swift` | New file — `enum PromptBuilder` |
| `coockery app/Services/PromptContext.swift` | No change required (it stays a plain data carrier) |

`PromptBuilder.swift` is a new source file; it must be added to the app target via `wire_cokkery.rb` (or a new Ruby script following the same `xcodeproj` gem pattern).

### PromptBuilder enum skeleton

```swift
// Services/PromptBuilder.swift
import Foundation

/// Centralised assembly for all Gemini prompt fragments.
/// All methods are pure (no I/O, no stored state) so they are trivially testable.
/// Call sites in GeminiClient compose these into system-instruction strings.
enum PromptBuilder {

    // MARK: - Schema / rules fragments (shared across recipe-gen methods)

    /// The canonical step-schema JSON example, inlined into the system prompt.
    /// Contains timerSeconds and requiresPhotoCheck — tested by PromptBuilderTests.
    static func stepSchemaJSON() -> String { ... }

    /// The recipe rules block ("5 to 8 steps...", "Use timerSeconds > 0...").
    /// Caller is responsible for trailing newline if needed.
    static func recipeRulesBlock() -> String { ... }

    // MARK: - Contextual clauses (from injected services / PromptContext)

    /// Equipment clause from EquipmentPreferences, or "" if no equipment set.
    static func equipmentClause() -> String {
        EquipmentPreferences.currentPromptDescription().map {
            "The user can cook with: \($0). Do NOT suggest recipes that require equipment they don't have."
        } ?? ""
    }

    /// Taste/pantry/planning clauses from a PromptContext. Each returns "" when nil
    /// so callers can join without guarding.
    static func tasteClause(_ ctx: PromptContext) -> String {
        ctx.tasteClause.map { "\($0) " } ?? ""
    }
    static func pantryClause(_ ctx: PromptContext) -> String {
        ctx.pantryClause.map { "\($0) " } ?? ""
    }
    static func planningClause(_ ctx: PromptContext) -> String {
        ctx.planningClause.map { "\($0) " } ?? ""
    }

    /// Epicure grounding clause from the injected grounding service.
    /// When the service returns "", this also returns "" so callers can interpolate safely.
    static func epicureGroundingClause(for ingredients: [String], grounding: EpicureGrounding) -> String {
        grounding.facts(forIngredients: ingredients)
    }
    static func epicureGroundingClauseForDish(_ dish: String, grounding: EpicureGrounding) -> String {
        grounding.facts(forDish: dish)
    }
}
```

### GeminiClient edit sites (all four methods)

**`suggestRecipes` (lines 48–101)**

Replace:
```swift
let equipmentClause = EquipmentPreferences.currentPromptDescription().map {
    "The user can cook with: \($0). Do NOT suggest recipes that require equipment they don't have."
} ?? ""
let pairingClause = grounding.facts(forIngredients: ingredients.map(\.name))
let tasteContext = context.tasteClause.map { "\($0) " } ?? ""
let pantryContext = context.pantryClause.map { "\($0) " } ?? ""
let planningContext = context.planningClause.map { "\($0) " } ?? ""
let system = """
You are a cooking assistant. … \(equipmentClause) \(pairingClause) \(tasteContext)\(pantryContext)\(planningContext)Return ONLY …
```

With:
```swift
let eq  = PromptBuilder.equipmentClause()
let grnd = PromptBuilder.epicureGroundingClause(for: ingredients.map(\.name), grounding: grounding)
let taste = PromptBuilder.tasteClause(context)
let pantry = PromptBuilder.pantryClause(context)
let plan  = PromptBuilder.planningClause(context)
let schema = PromptBuilder.stepSchemaJSON()
let rules  = PromptBuilder.recipeRulesBlock()
let system = """
You are a cooking assistant. … \(eq) \(grnd) \(taste)\(pantry)\(plan)Return ONLY valid JSON …

\(schema)

\(rules)
"""
```

Whitespace note: the original `suggestRecipes` prompt has `\(tasteContext)\(pantryContext)\(planningContext)` with no separator between them — the trailing space in each clause provides the separation. `PromptBuilder.tasteClause/pantryClause/planningClause` must preserve that trailing-space behaviour. Document in the commit message if this was normalised.

**`suggestRecipesForDish` (lines 103–155)**

Replace the identical `equipmentClause` block and copy-pasted schema JSON with `PromptBuilder` calls. The `pairingClause` for a dish calls `PromptBuilder.epicureGroundingClauseForDish`.

**`recipeChat` (lines 157–258)**

The `equipmentClause`, `anchor`, and `pairingClause` blocks are replaced with `PromptBuilder` calls. The `anchor` block is *specific to recipeChat context* (it inspects `context.dish` and `context.ingredients` to build a session-scoped anchor sentence) — it stays inline in `recipeChat` rather than being extracted, because it depends on `RecipeChatContext` not `PromptContext`. Only the schema JSON and rules are moved to `PromptBuilder`.

**`chatStream` (lines 293–350)**

The `chatStream` method only assembles a short step-context system prompt (no recipe schema needed). Its `safeRecipeName` and `safeInstruction` variables stay inline. No `PromptBuilder` extraction needed here; the method is already minimal. Documenting this explicitly so the implementer does not over-extract.

### Test list

New test file: `coockery appTests/PromptBuilderTests.swift`

Tests:

1. `testStepSchemaJSONContainsTimerSeconds` — `#expect(PromptBuilder.stepSchemaJSON().contains("timerSeconds"))`.
2. `testStepSchemaJSONContainsRequiresPhotoCheck` — `#expect(PromptBuilder.stepSchemaJSON().contains("requiresPhotoCheck"))`.
3. `testEquipmentClauseEmptyWhenNoPreference` — temporarily clear `EquipmentPreferences`; assert `PromptBuilder.equipmentClause() == ""`.
4. `testTasteClausePreservesTrailingSpace` — `PromptContext(tasteClause: "test")` → assert result ends with `" "`.
5. `testEmptyContextProducesEmptyClauses` — `PromptContext()` → all three clauses return `""`.
6. `testEpicureGroundingClauseReturnsEmptyWhenServiceReturnsEmpty` — inject a stub grounding that returns `""`; assert result is `""`.

Regression proof: `RecipeParsingTests` + `EpicureGroundingTests` run unchanged and green.

If any of those live-API tests fail after the extraction, the extraction changed prompt content — revert and investigate byte-for-byte.

### Out of scope

- `chatStream` prompt refactoring (already minimal).
- SPM modularisation of `PromptBuilder` (post-2.0, per roadmap §4).
- Changing prompt wording, temperature, or model selection.

---

## H3 — Share dish + trust layer + parked dark-mode fixes (ranks 22 + 23 + parked)

This package bundles three closely related concerns that share no schema impact and touch an
overlapping set of files. Building them together avoids three separate PRs modifying
`RecipePreviewView.swift` and `RecipeCard.swift`.

### H3-A: Share dish via UIActivityViewController (rank 22)

**Why**

The "Share dish" button/text referenced in `CompletionView` has no implementation — the `CompletionView.actions` block (line 219) renders only a "Done" ghost button and an "Add to favorites" primary button. No share button exists yet. This is the highest non-paid acquisition lever for a solo dev, and the H1 hero-fix now makes `heroImageData` reliably available.

**Files to edit**

| File | Change |
|---|---|
| `coockery app/Views/Completion/CompletionView.swift` | Add share button + `ShareSheet` call |
| `coockery app/Views/Shared/ShareSheet.swift` | New file — `UIViewControllerRepresentable` wrapper |

**ShareSheet skeleton**

```swift
// Views/Shared/ShareSheet.swift
import SwiftUI
import UIKit

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var onDismiss: (() -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in onDismiss?() }
        return vc
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
```

**CompletionView share button**

Add to `actions` VStack, above the "Add to favorites" button:

```swift
// Share button — waits for heroImageData; gradient fallback after 5s
Button {
    shareItem()
} label: {
    Label(isPreparingShare ? "Preparing…" : "Share dish",
          systemImage: isPreparingShare ? "hourglass" : "square.and.arrow.up")
}
.disabled(isPreparingShare)
.accessibilityLabel(isPreparingShare ? "Preparing share" : "Share this dish")
```

New `@State`:

```swift
@State private var isPreparingShare = false
@State private var showShareSheet = false
@State private var shareItems: [Any] = []
```

Share action:

```swift
private func shareItem() {
    isPreparingShare = true
    Task {
        // Wait up to 5s for the hero image; fall back to gradient data or nil.
        let deadline = Date().addingTimeInterval(5)
        while heroImageData == nil, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(200))
        }
        var items: [Any] = ["\(recipe.name) — made with Cokkery"]
        if let data = heroImageData,
           let composed = compositeWithWatermark(data) {
            items.insert(composed, at: 0)
        }
        shareItems = items
        isPreparingShare = false
        showShareSheet = true
    }
}
```

Watermark composition:

```swift
private func compositeWithWatermark(_ imageData: Data) -> UIImage? {
    guard let base = UIImage(data: imageData) else { return nil }
    let renderer = UIGraphicsImageRenderer(size: base.size)
    return renderer.image { ctx in
        base.draw(at: .zero)
        let text = "Cokkery"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: base.size.width * 0.04, weight: .semibold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.75)
        ]
        let size = text.size(withAttributes: attrs)
        let margin = base.size.width * 0.03
        text.draw(at: CGPoint(
            x: base.size.width - size.width - margin,
            y: base.size.height - size.height - margin
        ), withAttributes: attrs)
    }
}
```

Add `.sheet(isPresented: $showShareSheet)` in the view body.

### H3-B: Visible trust layer (rank 23)

**Why**

The on-device badge converts a real technical fact — Epicure grounded this suggestion — into a visible, screenshot-able claim. `RecipePreviewView.trustRow` already exists (lines 81–88) and renders trust pills. This adds one new pill when Epicure contributed, and a `PrivacyExplainerSheet` reachable from the provenance footer.

**The epicureGrounded Bool thread**

Roadmap rank 23: "thread a Bool through RecipeDTO — wire-format only, NO schema change."

`RecipeDTO` is the wire-format DTO (not persisted via SwiftData). Adding a `Bool` field is safe:

```swift
// Models/Recipe.swift — RecipeDTO
struct RecipeDTO: Codable, Hashable, Identifiable {
    // ... existing fields ...
    /// True when Epicure grounding contributed a non-empty pairingClause to this recipe's
    /// generation call. Wire-format only — not persisted to SwiftData Recipe @Model.
    var epicureGrounded: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, name
        case summary = "description"
        case totalMinutes, difficulty, heroImageURL
        case matchedIngredients, missingIngredients, steps
        // epicureGrounded is NOT in CodingKeys — it is set by GeminiClient post-decode,
        // not read from JSON (Gemini does not return it).
    }
}
```

Because `epicureGrounded` is excluded from `CodingKeys`, it is not decoded from Gemini JSON
and defaults to `false`. GeminiClient sets it post-decode:

```swift
// In suggestRecipes, after decoding:
let pairingClause = PromptBuilder.epicureGroundingClause(for: ingredients.map(\.name), grounding: grounding)
var recipes = try JSONDecoder().decode(RecipeListPayload.self, from: jsonData).recipes
if !pairingClause.isEmpty {
    recipes = recipes.map { var r = r; r.epicureGrounded = true; return r }
}
return recipes
```

Same pattern in `suggestRecipesForDish` and `recipeChat`.

**OnDeviceBadge component**

```swift
// Views/Shared/OnDeviceBadge.swift
import SwiftUI

/// "On-device" trust pill shown when Epicure grounding contributed to a suggestion.
struct OnDeviceBadge: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .semibold))
            Text("On-device")
                .font(AppFont.text(12, weight: .semibold))
        }
        .foregroundStyle(AppColor.accent)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(AppColor.accent.opacity(0.14)), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Personalised on-device by Epicure")
    }
}
```

**RecipePreviewView — add OnDeviceBadge to trustRow**

`trustRow` (line 81) is a `FlowLayout`. Add the badge conditionally:

```swift
private var trustRow: some View {
    FlowLayout(spacing: 8) {
        trustPill(icon: "checkmark.seal.fill", text: "Made for your kitchen")
        if hasDonenessCheck {
            trustPill(icon: "camera.viewfinder", text: "Doneness check")
        }
        if recipe.epicureGrounded {
            OnDeviceBadge()
        }
    }
}
```

`RecipePreviewView` already receives a `RecipeDTO` — no propagation changes at call sites beyond passing the DTO that GeminiClient now marks.

**PrivacyExplainerSheet**

```swift
// Views/Shared/PrivacyExplainerSheet.swift
import SwiftUI

struct PrivacyExplainerSheet: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                Text("How Cokkery uses your data")
                    .font(AppFont.display(22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .padding(.top, 8)

                privacyRow(
                    icon: "lock.fill",
                    title: "Flavor pairing — stays on your phone",
                    body: "Epicure, the ingredient-affinity model, runs entirely on-device. No ingredients or cooking history are sent to a server for pairing."
                )
                privacyRow(
                    icon: "lock.fill",
                    title: "Taste profile — stays on your phone",
                    body: "Your ratings and cook history build a private taste profile via on-device computation. This data never leaves your iPhone."
                )
                privacyRow(
                    icon: "network",
                    title: "Recipe suggestions — uses Vertex AI",
                    body: "Cokkery sends your ingredient list (and optionally your equipment preferences) to Google's Vertex AI to generate recipe suggestions. This is the only data that leaves your device."
                )
            }
            .padding(.horizontal, AppSpacing.edge)
            .padding(.bottom, 40)
        }
        .background(AppColor.background.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func privacyRow(icon: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppColor.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(AppFont.text(15, weight: .semibold)).foregroundStyle(AppColor.textPrimary)
                Text(body).font(AppFont.text(14, weight: .regular)).foregroundStyle(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
```

**RecipePreviewView — provenance footer tap**

The `provenanceFooter` (line 107) currently has `.accessibilityElement(children: .combine)` but is not tappable. Make it a `Button` that presents the explainer:

```swift
// Add state:
@State private var showPrivacyExplainer = false

// Replace provenanceFooter from a plain HStack to a Button:
private var provenanceFooter: some View {
    Button {
        showPrivacyExplainer = true
    } label: {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
            Text("AI-suggested and tuned to your kitchen. Trust your senses on doneness and food safety.")
                .font(AppFont.text(12, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("About how Cokkery uses your data")
    .sheet(isPresented: $showPrivacyExplainer) {
        PrivacyExplainerSheet()
    }
}
```

**ProfileView — add privacy explainer entry**

Add a new card section to `ProfileView.body` (after `voiceControlCard`):

```swift
// State:
@State private var showPrivacyExplainer = false

// New card in the ScrollView VStack:
private var privacyCard: some View {
    VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
        Text("Privacy").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
        Button {
            showPrivacyExplainer = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("How Cokkery uses your data")
                        .font(AppFont.text(15, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("On-device AI, taste profile, and Vertex AI explained.")
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(AppSpacing.smPlus)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: AppRadius.card))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("How Cokkery uses your data")
        .sheet(isPresented: $showPrivacyExplainer) { PrivacyExplainerSheet() }
    }
}
```

### H3-C: Parked dark-mode fixes

**Why these are parked lows**

`RecipeCard.swift` uses `Color.black.opacity(...)` for glass tints at three sites (lines 100, 134, 164) and one error background (line 147). In dark mode, `Color.black.opacity` over a dark background produces near-invisible or overly dark overlays. `CompletionView.swift` uses it at line 107 (circle stroke) and line 115 (loading overlay). `Info.plist` forces `UIStatusBarStyleDarkContent` (always-dark-text status bar) regardless of colour scheme.

These are "parked lows" — not crash-level bugs but brand-quality issues that affect every dark-mode user.

**RecipeCard.swift fixes**

| Line | Current | Replacement |
|---|---|---|
| 100 (favoriteButton glassEffect tint) | `Color.black.opacity(0.2)` | `Color.primary.opacity(0.18)` |
| 134 (retry pill glassEffect tint) | `Color.black.opacity(0.25)` | `Color.primary.opacity(0.22)` |
| 147 (error text background) | `Capsule().fill(Color.black.opacity(0.32))` | `Capsule().fill(Color.primary.opacity(0.28))` |
| 164 (generating pill glassEffect tint) | `Color.black.opacity(0.22)` | `Color.primary.opacity(0.20)` |

`Color.primary` is white in dark mode and black in light mode, so tints adapt correctly. The opacity values are matched to preserve visual weight in light mode.

**CompletionView.swift fixes**

| Line | Current | Replacement |
|---|---|---|
| 107 (circle stroke overlay) | `Color.black.opacity(0.06)` | `Color.primary.opacity(0.06)` |
| 115 (loading overlay fill) | `Color.black.opacity(0.15)` | `Color.primary.opacity(0.15)` |

**Info.plist — UIStatusBarStyle**

Remove the forced `UIStatusBarStyleDarkContent` entry. SwiftUI manages status bar style based on `preferredColorScheme` automatically from iOS 15 onwards. Forcing it to `DarkContent` means the status bar reads wrong in dark mode (dark text on a dark background at some points in the cooking flow). The correct fix is to remove the forced value and let the system manage it. The `DonenessCheckView` and `IngredientCaptureView` use `.preferredColorScheme(.dark)` appropriately for their dark-background camera UIs — those are screen-level overrides and are unaffected by removing the Info.plist default.

Edit: remove the two lines:
```xml
<key>UIStatusBarStyle</key>
<string>UIStatusBarStyleDarkContent</string>
```

### Files to edit (full H3 list)

| File | Change |
|---|---|
| `coockery app/Views/Completion/CompletionView.swift` | Share button + shareItem() + compositeWithWatermark + @State |
| `coockery app/Views/Shared/ShareSheet.swift` | New file |
| `coockery app/Views/Shared/OnDeviceBadge.swift` | New file |
| `coockery app/Views/Shared/PrivacyExplainerSheet.swift` | New file |
| `coockery app/Views/Recipes/RecipePreviewView.swift` | trustRow badge + provenanceFooter as tappable button + showPrivacyExplainer state |
| `coockery app/Views/Profile/ProfileView.swift` | privacyCard + showPrivacyExplainer state |
| `coockery app/Models/Recipe.swift` | `RecipeDTO.epicureGrounded: Bool = false` (excluded from CodingKeys) |
| `coockery app/Services/GeminiClient.swift` | Set `epicureGrounded = true` post-decode in suggestRecipes / suggestRecipesForDish / recipeChat |
| `coockery app/Views/Recipes/RecipeCard.swift` | `Color.primary.opacity(...)` replacements (4 sites) |
| `coockery app/Views/Completion/CompletionView.swift` | `Color.primary.opacity(...)` replacements (2 sites) |
| `coockery app/Info.plist` | Remove UIStatusBarStyle forced entry |

New files (`ShareSheet.swift`, `OnDeviceBadge.swift`, `PrivacyExplainerSheet.swift`) must be added to the app target via `wire_cokkery.rb`.

### Test list

New test file: `coockery appTests/TrustLayerTests.swift`

Tests:

1. `testEpicureGroundedFlagSetWhenPairingClauseNonEmpty` — call `suggestRecipes` with a stub client that returns a non-empty pairingClause; assert every returned `RecipeDTO.epicureGrounded == true`.
2. `testEpicureGroundedFlagFalseWhenPairingClauseEmpty` — stub grounding returns `""`; assert `epicureGrounded == false` on all returned DTOs.
3. `testRecipeDTORoundTripDoesNotPersistEpicureGrounded` — encode a `RecipeDTO` with `epicureGrounded = true` to JSON, decode back; assert the decoded DTO's `epicureGrounded == false` (because the key is absent from CodingKeys).
4. `testShareItemContainsRecipeName` — call `shareItem()` with `heroImageData = nil`; after 5s fallback, assert `shareItems` contains a `String` ending with "— made with Cokkery".
5. `testWatermarkCompositionProducesNonNilImage` — pass valid JPEG data to `compositeWithWatermark`; assert result is non-nil.

### Out of scope

- Privacy policy document (submission-time work, rank 26).
- App Store nutrition label.
- In-app feed or social posting.
- Changing the provenance footer copy.
- Dark mode for `DonenessCheckView` or `IngredientCaptureView` (their forced `.dark` is intentional for camera UIs).

---

## H4 — Persist in-cooking chat (rank 24)

### Why

`ChatViewModel.messages` is `[Message]` held only in memory. When the user dismisses `CookingModeView` mid-session (e.g. to check a timer, switch apps) and resumes the same session, the chat is empty. The session is identified by `CookingSession.id`; a resume path already exists in `CookingViewModel`. The gap is purely the chat transcript not being written to or read from the session.

The roadmap (rank 24) explicitly says: "PREFER a compact JSON blob field (`chatTranscriptData: Data?` on `CookingSession`) over a relationship; that is still a schema change => V5: freeze V4 as nested copies, V5 takes live classes, lightweight V4->V5 stage, frozen V4 fixture + chained MigrationTests."

A `Data?` blob storing a JSON-encoded `[StoredChatMessage]` array is a single lightweight-migration-compatible field addition. It avoids the relationship-migration risk that made the original `chatHistory` dead weight (dropped in V2). Cap the stored transcript at the last 50 messages to bound blob size.

### Schema change: V4 → V5

**Checksum lesson applies.** Before writing a single line of V5, V4 must be frozen as nested copies following the V1/V2/V3 pattern. The live top-level classes (`Recipe`, `CookingStep`, `CookingSession`, `PantryItem`, `MealPlan`, `MealSlot`) must not be edited until V5 is declared.

Step 1: Freeze V4 as nested copies inside `CokkerySchemaV4.swift`.

The current `CokkerySchemaV4.swift` only declares the schema enum pointing to live classes. Add the frozen nested copies:

```swift
// In CokkerySchemaV4.swift — add nested copies:
enum CokkerySchemaV4: VersionedSchema {
    static var versionIdentifier = Schema.Version(4, 0, 0)
    static var models: [any PersistentModel.Type] {
        [CokkerySchemaV4.Recipe.self,
         CokkerySchemaV4.CookingStep.self,
         CokkerySchemaV4.CookingSession.self,
         CokkerySchemaV4.PantryItem.self,
         CokkerySchemaV4.MealPlan.self,
         CokkerySchemaV4.MealSlot.self]
    }

    @Model final class Recipe { /* exact copy of live Recipe at V4 freeze */ }
    @Model final class CookingStep { /* exact copy */ }
    @Model final class CookingSession { /* exact copy — note: no chatTranscriptData yet */ }
    @Model final class PantryItem { /* exact copy */ }
    @Model final class MealPlan { /* exact copy */ }
    @Model final class MealSlot { /* exact copy */ }
}
```

The freeze copies must hash-match the on-disk V4 store. Copy attribute-by-attribute from the live models — any divergence (even an `@Attribute` option or a `var` vs `let`) will cause SwiftData to report a version mismatch.

Step 2: Declare V5 in a new file `CokkerySchemaV5.swift`:

```swift
// Schema/CokkerySchemaV5.swift
import Foundation
import SwiftData

/// V5 schema — activates H4 (chat persistence, rank 24, Phase 5 hardening).
/// Adds: CookingSession.chatTranscriptData (compact JSON blob, last 50 messages).
/// V5 references the LIVE top-level @Model classes.
/// When V6 ships, V5 must be frozen as nested copies following the V1/V2/V3/V4 pattern.
enum CokkerySchemaV5: VersionedSchema {
    static var versionIdentifier = Schema.Version(5, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self,
         PantryItem.self, MealPlan.self, MealSlot.self]
    }
}
```

Step 3: Add `chatTranscriptData: Data?` to the live `CookingSession.swift`:

```swift
// CookingSession.swift — add field
/// Compact JSON blob of the last 50 in-cooking chat messages for this session.
/// Encoded as [StoredChatMessage] via JSONEncoder. nil = no chat in this session.
/// Must pass through StringSanitizer if user text is re-injected into prompts.
var chatTranscriptData: Data?
```

Step 4: Update `CokkeryMigrationPlan.swift`:

```swift
enum CokkeryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [CokkerySchemaV1.self, CokkerySchemaV2.self, CokkerySchemaV3.self,
         CokkerySchemaV4.self, CokkerySchemaV5.self]
    }
    static var stages: [MigrationStage] {
        [migrateV1toV2, migrateV2toV3, migrateV3toV4, migrateV4toV5]
    }
    // ... existing stages ...
    static let migrateV4toV5 = MigrationStage.lightweight(
        fromVersion: CokkerySchemaV4.self,
        toVersion: CokkerySchemaV5.self
    )
}
```

Lightweight migration is safe: `chatTranscriptData` is `Data?` with no default required — SwiftData sets optional fields to `nil` automatically.

### StoredChatMessage type

```swift
// Models/CookingSession.swift (or a new StoredChatMessage.swift)
struct StoredChatMessage: Codable {
    let id: UUID
    let roleRaw: String   // "user" or "assistant"
    let content: String
    let timestamp: Date
    // imageJPEG is intentionally NOT stored — too large for a transcript blob.
    // A user photo in the chat is not re-rendered on resume; only text is persisted.
}
```

Photo turns are stored as text-only (the `content` field). The raw image data is never persisted to the blob — the blob is for resume context continuity, not a full-fidelity replay.

### ChatViewModel changes

`ChatViewModel` needs a `sessionID: UUID` injected so it can read/write the correct session.

```swift
// ChatViewModel — additions
private let sessionID: UUID
private let modelContext: ModelContext
private let maxStoredMessages = 50

init(env: AppEnvironment, recipe: RecipeDTO, currentStep: CookingStepDTO,
     sessionID: UUID, modelContext: ModelContext) {
    self.env = env
    self.recipe = recipe
    self.currentStep = currentStep
    self.sessionID = sessionID
    self.modelContext = modelContext
}

/// Load transcript from the session blob on init (called from CookingModeView onAppear).
func loadTranscript() {
    let descriptor = FetchDescriptor<CookingSession>(
        predicate: #Predicate { $0.id == sessionID }
    )
    guard let session = try? modelContext.fetch(descriptor).first,
          let data = session.chatTranscriptData,
          let stored = try? JSONDecoder().decode([StoredChatMessage].self, from: data)
    else { return }
    messages = stored.map { s in
        Message(id: s.id, role: ChatRole(rawValue: s.roleRaw) ?? .user,
                content: s.content, timestamp: s.timestamp)
    }
}

/// Persist the current transcript to the session blob (call after each assistant reply).
private func persistTranscript() {
    let capped = messages.suffix(maxStoredMessages)
    let stored = capped.map { m in
        StoredChatMessage(id: m.id, roleRaw: m.role.rawValue,
                          content: m.content, timestamp: m.timestamp)
    }
    guard let data = try? JSONEncoder().encode(stored) else { return }
    let descriptor = FetchDescriptor<CookingSession>(
        predicate: #Predicate { $0.id == sessionID }
    )
    guard let session = try? modelContext.fetch(descriptor).first else { return }
    session.chatTranscriptData = data
    save(modelContext)
}
```

`persistTranscript()` is called at the end of the streaming loop in `send(_:imageJPEG:)`, after `isStreaming = false`.

`CookingModeView` (or `CookingViewModel`) injects the `sessionID` and `modelContext` into `ChatViewModel` at construction. `CookingModeView` calls `chat.loadTranscript()` in `.onAppear`.

### MigrationTests additions

Following the MakeV1FixtureStore + PRAGMA wal_checkpoint(TRUNCATE) + chained pattern:

1. `testV4StoreOpensThroughMigrationPlanWithChatTranscriptNil` — build a V4 store with a CookingSession, migrate to V5; assert `chatTranscriptData == nil` on the migrated session.
2. `testFrozenV4FixtureMigratesToV5` — same frozen-fixture pattern as `frozenV2FixtureMigratesToV3`: embed a Base64 V4 fixture (generated by running the V4 migration test and capturing the resulting store); assert the session survives.
3. `testV1MigratesCleanlyToV5Chained` — full V1→V2→V3→V4→V5 chain; assert name, rating, and pantry data survive; `chatTranscriptData == nil`.
4. `testChatTranscriptRoundTrips` — write a `CookingSession` with `chatTranscriptData` containing a 3-message transcript to a V5 container; reload; assert messages decode correctly and match.

Fixture generation: after writing the V4 store in `testV4StoreOpensThroughMigrationPlanWithChatTranscriptNil`, call `PRAGMA wal_checkpoint(TRUNCATE)` via SQLite3 before capturing the store bytes. Encode as `V4FixtureStore.base64` in a new struct in `TestFixtures/`.

### Files to edit (full H4 list)

| File | Change |
|---|---|
| `coockery app/Schema/CokkerySchemaV4.swift` | Add frozen nested copies of all V4 live models |
| `coockery app/Schema/CokkerySchemaV5.swift` | New file — declare V5 enum (references live classes) |
| `coockery app/Schema/CokkeryMigrationPlan.swift` | Add `CokkerySchemaV5.self` to schemas; add `migrateV4toV5` stage |
| `coockery app/Models/CookingSession.swift` | Add `chatTranscriptData: Data?` field |
| `coockery app/Models/StoredChatMessage.swift` | New file — `struct StoredChatMessage: Codable` |
| `coockery app/ViewModels/ChatViewModel.swift` | Add sessionID/modelContext init params; `loadTranscript()`; `persistTranscript()` |
| `coockery appTests/MigrationTests.swift` | V4→V5 tests + frozen V4 fixture + chained V1→V5 test |
| `coockery appTests/TestFixtures/V4FixtureStore.swift` | New file — Base64 frozen V4 fixture |

New source files (`CokkerySchemaV5.swift`, `StoredChatMessage.swift`) must be added to the correct target via `wire_cokkery.rb`. `V4FixtureStore.swift` goes to the test target only.

### Out of scope

- Searchable chat history across sessions.
- Cross-session chat context.
- Storing image attachments in the transcript blob.
- Chat export.

---

## Ordering and commit discipline

Execute packages in this order: **H1 → H2 → H3 → H4**.

H1 and H2 are independent of each other after H1 ships, but H3 depends on H2's `PromptBuilder` extraction for the `epicureGrounded` wiring (specifically the call sites in `GeminiClient`). H4 is fully independent and should be last (largest schema change, highest test surface).

Each package is one commit. Never use `git add -A` or `git add .` — stage only the files listed under "Files to edit" for that package. Commit trailer on every commit:

```
Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>
```

Build must be `BUILD SUCCEEDED` and unit suite green before each commit. If either fails, restore tree, commit nothing, mark status failed in the task log.

---

## Shared acceptance criteria (hardening success gate)

Drawn from roadmap §6 "Hardening (ranks 19–26)":

- The hero-image sleep anti-pattern is gone; `generateDishImage` is never called twice for the same recipe in a single session on a fast connection.
- Cross-tab backfill never stalls cooking-active requests.
- `PromptBuilder` consolidation passes `RecipeParsingTests` with no behaviour change; `EpicureGroundingTests` green.
- "Share dish" produces a watermarked image + caption via the system share sheet.
- The on-device badge is visible on `RecipePreviewView` for Epicure-grounded suggestions and is screenshot-ready.
- `PrivacyExplainerSheet` is reachable from both `RecipePreviewView` provenance footer and `ProfileView`.
- Dark-mode glass tints in `RecipeCard` and `CompletionView` are adaptive (no hardcoded black).
- In-cooking chat survives dismiss/resume within a session; transcript is capped at 50 messages.
- V4→V5 migration applies cleanly on a device carrying V4 data; MigrationTests all green including frozen V4 fixture.
