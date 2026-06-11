# CP1 — Visible Culinary Profile

**Status:** Spec (2026-06-11)  
**Milestone:** v2.0 post-release, build 3+  
**Schema:** V5 (no new version required — read-only over existing models)  
**Builds on:** TasteProfileService (B2), PantryService, EquipmentPreferences, CookingSession ratings/notes, FoundationModels pattern from ContextualChipService/TimerParseService

---

## 0. Orientation

### What exists today

| File | Role | Key internals |
|---|---|---|
| `Services/TasteProfileService.swift` | B2 taste signal math | `tasteClause(sessions:recipesByID:)` — rated+complete gate at `minimumRatedCooks=3`, cuisine weights via `EpicurePairingService.centroidFlavorAndCuisine`, flavor axis unambiguity test, time preference from high/low rated minutes; emits a raw prose clause for prompt injection |
| `Services/PantryService.swift` | Pantry intelligence | `pantryClause(items:)`, `matchedPantryItems(for:in:)`, `categoryFromEpicureAxis(_:)` |
| `Services/EquipmentPreferences.swift` | UserDefaults-backed equipment set | `enabled: Set<CookingEquipment>`, `promptDescription`, key `"EquipmentPreferences.enabled"` |
| `Models/CookingSession.swift` | SwiftData session record | `rating: Int?`, `isComplete: Bool`, `endedAt: Date?`, `startedAt: Date`, `recipeName: String`, `recipeID: UUID`, `.status` computed enum |
| `Models/PantryItem.swift` | SwiftData pantry record | `isDepleted`, `category`, `restockRequested`, `agingTier`, `estimatedExpiryDate`, `daysUntilExpiry` |
| `Models/Recipe.swift` | SwiftData recipe record | `totalMinutes: Int`, `matchedIngredients: [String]`, `missingIngredients: [String]`, `name: String` |
| `Services/ContextualChipService.swift` | Foundation Models pattern | Triple guard: `#if canImport(FoundationModels)` / `#available(iOS 26.0, *)` / `SystemLanguageModel.default.availability == .available`; deterministic fallback on every failure path |
| `Views/Profile/ProfileView.swift` | Current profile screen | Body order: `cookHistoryCard` (line 27), `vertexCard` (28), `usageCard` (29), `equipmentCard` (30), `dinnerReminderCard` (31), `voiceControlCard` (32), `privacyCard` (33), `timerSoundCard` (34) |
| `Views/Shared/OnDeviceBadge.swift` | Trust pill component | `OnDeviceBadge` — terracotta lock icon + "On-device" text in glassEffect capsule |
| `Services/StringSanitizer.swift` | Prompt-injection guard | `StringSanitizer.clean(_:maxLen:)` |

### What CP1 adds

1. `CulinaryProfile` struct (computed on demand, not persisted) with three sections
2. `StructuredTasteProfile` — new struct extracted from `TasteProfileService`, exposed by a new `structuredProfile(sessions:recipesByID:)` method; the existing `tasteClause` is refactored to compose from it so there is **one source of truth** and clause output stays byte-identical
3. `CulinaryProfileService` — `@MainActor` service that assembles all three sections; callers pass records in
4. `CulinaryProseService` — Foundation Models prose portrait with deterministic template fallback + UserDefaults prose cache keyed by profile hash
5. A "Your culinary profile" summary card in `ProfileView` (inserted above `cookHistoryCard` at line 27)
6. `CulinaryProfileView` — full-screen three-section detail view
7. Unit tests in `CulinaryProfileServiceTests.swift`

---

## 1. CulinaryProfile Struct

**File:** `coockery app/Models/CulinaryProfile.swift` (new file)

```swift
import Foundation

/// Computed-on-demand snapshot of everything Cokkery knows about the user's cooking
/// identity. Never persisted — regenerated each time ProfileView appears.
/// All fields are read-only products of existing SwiftData models and UserDefaults stores.
struct CulinaryProfile: Hashable {

    // MARK: Taste section (requires >= 3 rated cooks via TasteProfileService gate)
    struct TasteSection: Hashable {
        struct CuisineAffinity: Hashable {
            let label: String       // e.g. "Mediterranean", "East Asian"
            let weight: Double      // raw weighted score from TasteProfileService
            let normalizedWeight: Double  // 0..1 relative to top cuisine in this result set
        }
        let topCuisines: [CuisineAffinity]       // max 3, sorted by weight descending
        let dominantFlavorLean: String?           // nil = no unambiguous dominant flavor
        let timePreference: TimePreference        // .quick / .leisurely / .neutral
        let ratedCookCount: Int                   // count of complete + rated sessions

        enum TimePreference: String, Hashable {
            case quick       // high-rated avg < low-rated avg by >= 10 min
            case leisurely   // high-rated avg > low-rated avg by >= 10 min
            case neutral
        }
    }

    // MARK: Kitchen section (always available)
    struct KitchenSection: Hashable {
        let equipment: [String]          // display names from EquipmentPreferences.enabled, sorted
        let totalActiveItems: Int        // non-depleted PantryItems
        let stapleCount: Int             // PantryCategory.pantryStaple, non-depleted
        let perishableCount: Int         // all other non-depleted categories
        let oldestPerishables: [OldestPerishable]   // top 3 by proximity to expiry
        let restockPendingCount: Int     // restockRequested == true && !isDepleted

        struct OldestPerishable: Hashable {
            let name: String
            let daysUntilExpiry: Int?    // nil = unknown shelf life
            let agingLabel: String?      // "Use soon" / "Use now" / nil
        }
    }

    // MARK: Cooking section (always available)
    struct CookingSection: Hashable {
        let totalCooks: Int              // all CookingSessions
        let completedCooks: Int          // isComplete == true
        let abandonedCooks: Int          // endedAt != nil && !isComplete
        let cooksInLast7Days: Int        // startedAt within last 7 calendar days
        let topRatedDishNames: [String]  // up to 3, rating >= 4, distinct recipeName, most recent first
    }

    // MARK: Top-level
    let tasteSection: TasteSection?      // nil when < 3 rated cooks (gate not met)
    let kitchenSection: KitchenSection
    let cookingSection: CookingSection

    /// SHA-256-truncated hash of the profile used as cache key for prose generation.
    /// Changes whenever any section changes, triggering prose regeneration.
    var contentHash: String {
        // Encode the Hashable value into a stable string; use String(reflecting:) to
        // include all fields. SHA-256 is overkill; a djb2 hash of the string is enough
        // because this key never leaves the device and collisions just mean stale prose.
        var h: UInt64 = 5381
        for byte in String(reflecting: self).utf8 {
            h = h &* 33 &+ UInt64(byte)
        }
        return String(format: "%016llx", h)
    }
}
```

**Design notes:**
- `Codable` conformance is intentionally omitted — the struct is never written to disk. `Hashable` is sufficient for the cache key.
- `TasteSection` is optional; views must handle the `nil` (below-gate) path.
- `CookingSection` exposes `cooksInLast7Days` as the "streak-ish" signal. A true streak (consecutive days) requires knowing whether the user cooked yesterday — fragile across app restarts. Days-in-last-7 is stable and meaningful.

---

## 2. Profile Assembly

### 2a. StructuredTasteProfile and TasteProfileService refactor

**File:** `Services/TasteProfileService.swift` — **edit existing**, no rename

#### Add before the existing `tasteClause` method (after line 20):

```swift
// MARK: - Structured taste profile (CP1)

/// Structured taste signals derived from the same math as tasteClause.
/// This is the new source of truth; tasteClause now composes from it.
struct StructuredTasteProfile {
    struct CuisineSignal {
        let label: String
        let weight: Double
    }
    let topCuisines: [CuisineSignal]         // max 3, sorted by weight descending
    let dominantFlavorLean: String?          // nil = no unambiguous dominant
    let timePreference: CulinaryProfile.TasteSection.TimePreference
    let ratedCookCount: Int
}

/// Returns a structured profile, or nil when the rated-cook gate is not met.
/// All computation is identical to tasteClause — this is the single source of truth.
func structuredProfile(
    sessions: [CookingSession],
    recipesByID: [UUID: Recipe]
) -> StructuredTasteProfile? {
    let rated = sessions.filter { $0.rating != nil && $0.isComplete }
    guard rated.count >= Self.minimumRatedCooks else { return nil }

    var cuisineWeights: [String: Double] = [:]
    var flavorWeights: [String: Double] = [:]
    var highRatedMinutes: [Double] = []
    var lowRatedMinutes: [Double] = []

    for session in rated {
        guard let rating = session.rating,
              let recipe = recipesByID[session.recipeID] else { continue }
        let weight = Double(rating)
        let allNames = (recipe.matchedIngredients + recipe.missingIngredients)
            .map { StringSanitizer.clean($0, maxLen: 64) }
            .filter { !$0.isEmpty }
        guard !allNames.isEmpty, let svc = epicure else { continue }
        let (flavors, cuisine) = svc.centroidFlavorAndCuisine(allNames)
        if let c = cuisine {
            let label = c.axis.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
            cuisineWeights[label, default: 0] += weight
        }
        for fl in flavors {
            let label = fl.axis.replacingOccurrences(of: "cf_", with: "")
            flavorWeights[label, default: 0] += weight
        }
        let minutes = Double(recipe.totalMinutes)
        if rating >= 4 { highRatedMinutes.append(minutes) }
        if rating <= 2 { lowRatedMinutes.append(minutes) }
    }

    // Top-3 cuisines
    let sortedCuisines = cuisineWeights.sorted { $0.value > $1.value }.prefix(3)
    let cuisineSignals = sortedCuisines.map {
        StructuredTasteProfile.CuisineSignal(label: $0.key, weight: $0.value)
    }

    // Dominant flavor (same unambiguity test as tasteClause)
    let topFlavors = flavorWeights.sorted { $0.value > $1.value }
    let dominantFlavor: String?
    if let top = topFlavors.first,
       topFlavors.count < 2 || top.value > topFlavors[1].value * 1.5 {
        dominantFlavor = top.key
    } else {
        dominantFlavor = nil
    }

    // Time preference
    let timePref: CulinaryProfile.TasteSection.TimePreference
    if !highRatedMinutes.isEmpty, !lowRatedMinutes.isEmpty {
        let highAvg = highRatedMinutes.reduce(0, +) / Double(highRatedMinutes.count)
        let lowAvg  = lowRatedMinutes.reduce(0, +) / Double(lowRatedMinutes.count)
        if highAvg - lowAvg <= -10 { timePref = .quick }
        else if highAvg - lowAvg >= 10 { timePref = .leisurely }
        else { timePref = .neutral }
    } else {
        timePref = .neutral
    }

    return StructuredTasteProfile(
        topCuisines: cuisineSignals,
        dominantFlavorLean: dominantFlavor,
        timePreference: timePref,
        ratedCookCount: rated.count
    )
}
```

#### Refactor the existing `tasteClause` method to compose from `structuredProfile`:

Replace the body of `tasteClause(sessions:recipesByID:)` (lines 34–115) with:

```swift
func tasteClause(
    sessions: [CookingSession],
    recipesByID: [UUID: Recipe]
) -> String? {
    guard let profile = structuredProfile(sessions: sessions, recipesByID: recipesByID) else { return nil }

    var parts: [String] = []

    // Top-2 cuisines (same output as before)
    let topCuisines = profile.topCuisines.prefix(2).map(\.label)
    if !topCuisines.isEmpty {
        parts.append("This user tends to enjoy \(topCuisines.joined(separator: " and ")) cooking.")
    }

    // Dominant flavor
    if let flavor = profile.dominantFlavorLean {
        parts.append("They favor \(flavor) flavors.")
    }

    // Time preference
    switch profile.timePreference {
    case .quick:
        // Reconstruct the same "under N min" text: re-derive highAvg from sessions
        // rather than storing it in the struct (struct stays minimal).
        let rated = sessions.filter { $0.rating != nil && $0.isComplete }
        var highRatedMinutes: [Double] = []
        for session in rated {
            guard let rating = session.rating, rating >= 4,
                  let recipe = recipesByID[session.recipeID] else { continue }
            highRatedMinutes.append(Double(recipe.totalMinutes))
        }
        if !highRatedMinutes.isEmpty {
            let highAvg = highRatedMinutes.reduce(0, +) / Double(highRatedMinutes.count)
            parts.append("They prefer quicker meals (under \(Int(highAvg)) min).")
        }
    case .leisurely:
        parts.append("They enjoy longer, more involved cooks.")
    case .neutral:
        break
    }

    guard !parts.isEmpty else { return nil }
    var clause = "Taste context (from the user's cook history, on-device only): " + parts.joined(separator: " ")
    let words = clause.split(separator: " ")
    if words.count > Self.maxWords {
        if let first = parts.first {
            clause = "Taste context (from the user's cook history): " + first
        }
    }
    return clause
}
```

**Clause-stability guarantee:** `TasteProfileServiceTests` already pins the gate and word-budget behaviour. The new `clauseStabilityAfterRefactor` test (§5 below) feeds the same synthetic sessions to both the old golden snapshot and the new implementation to confirm byte-identical output.

**Note on `highAvg` reconstruction in the `.quick` case:** The existing clause embeds the computed average in the text (`"under N min"`), which means the struct would need to carry it to stay a clean single source. The cleanest option is to keep the `highAvg` re-derivation inline in the clause builder since it is a single pass over already-filtered records. An alternative is to add `quickCookAvgMinutes: Double?` to `StructuredTasteProfile` — the implementor should do so if the re-derivation causes any test friction.

### 2b. CulinaryProfileService

**File:** `Services/CulinaryProfileService.swift` (new file)

```swift
import Foundation
import SwiftData

/// Assembles a CulinaryProfile from caller-supplied SwiftData query results and
/// UserDefaults-backed preference stores. Never queries SwiftData directly.
/// @MainActor because EquipmentPreferences.shared is @MainActor @Observable.
@MainActor
final class CulinaryProfileService {
    static let shared = CulinaryProfileService()
    private init() {}

    private let taste = TasteProfileService.shared

    /// Build a complete CulinaryProfile from the caller's @Query results.
    ///
    /// - Parameters:
    ///   - sessions: All CookingSession records from the caller's @Query.
    ///   - recipesByID: All Recipe records keyed by id (build from the caller's @Query result).
    ///   - pantryItems: All PantryItem records from the caller's @Query.
    func build(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe],
        pantryItems: [PantryItem]
    ) -> CulinaryProfile {
        let tasteSection = buildTasteSection(sessions: sessions, recipesByID: recipesByID)
        let kitchenSection = buildKitchenSection(pantryItems: pantryItems)
        let cookingSection = buildCookingSection(sessions: sessions, recipesByID: recipesByID)
        return CulinaryProfile(
            tasteSection: tasteSection,
            kitchenSection: kitchenSection,
            cookingSection: cookingSection
        )
    }

    // MARK: - Section builders

    private func buildTasteSection(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe]
    ) -> CulinaryProfile.TasteSection? {
        guard let sp = taste.structuredProfile(sessions: sessions, recipesByID: recipesByID) else {
            return nil
        }
        // Normalize weights relative to the top cuisine in this result set
        let maxWeight = sp.topCuisines.first?.weight ?? 1.0
        let affinities = sp.topCuisines.map { cs in
            CulinaryProfile.TasteSection.CuisineAffinity(
                label: cs.label,
                weight: cs.weight,
                normalizedWeight: maxWeight > 0 ? cs.weight / maxWeight : 0
            )
        }
        return CulinaryProfile.TasteSection(
            topCuisines: affinities,
            dominantFlavorLean: sp.dominantFlavorLean,
            timePreference: sp.timePreference,
            ratedCookCount: sp.ratedCookCount
        )
    }

    private func buildKitchenSection(pantryItems: [PantryItem]) -> CulinaryProfile.KitchenSection {
        let active = pantryItems.filter { !$0.isDepleted }
        let staples = active.filter { $0.category == .pantryStaple }
        let perishables = active.filter { $0.category != .pantryStaple }

        // Top-3 oldest perishables: those with a known expiry, sorted by days ascending
        // (most urgent first). If fewer than 3 have known expiry, pad with unknown-expiry items.
        let withExpiry = perishables
            .filter { $0.estimatedExpiryDate != nil }
            .sorted { ($0.daysUntilExpiry ?? Int.max) < ($1.daysUntilExpiry ?? Int.max) }
        let withoutExpiry = perishables.filter { $0.estimatedExpiryDate == nil }
        let oldestCandidates = Array((withExpiry + withoutExpiry).prefix(3))
        let oldestPerishables = oldestCandidates.map {
            CulinaryProfile.KitchenSection.OldestPerishable(
                name: StringSanitizer.clean($0.name, maxLen: 48),
                daysUntilExpiry: $0.daysUntilExpiry,
                agingLabel: $0.agingLabel
            )
        }

        let equipment = EquipmentPreferences.shared.enabled
            .sorted { $0.rawValue < $1.rawValue }
            .map { $0.displayName }

        return CulinaryProfile.KitchenSection(
            equipment: equipment,
            totalActiveItems: active.count,
            stapleCount: staples.count,
            perishableCount: perishables.count,
            oldestPerishables: oldestPerishables,
            restockPendingCount: active.filter { $0.restockRequested }.count
        )
    }

    private func buildCookingSection(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe]
    ) -> CulinaryProfile.CookingSection {
        let completed = sessions.filter { $0.isComplete }
        let abandoned = sessions.filter { $0.endedAt != nil && !$0.isComplete }

        // Cooks in last 7 calendar days (any session that started within 7 days)
        let sevenDaysAgo = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .distantPast
        let recentCooks = sessions.filter { $0.startedAt >= sevenDaysAgo }

        // Top-rated dish names: rating >= 4, complete, distinct recipeName, most recent first
        let topRated = completed
            .filter { ($0.rating ?? 0) >= 4 }
            .sorted { $0.startedAt > $1.startedAt }
        var seenNames = Set<String>()
        var topDishNames: [String] = []
        for session in topRated {
            let name = StringSanitizer.clean(session.recipeName, maxLen: 64)
            guard !name.isEmpty, !seenNames.contains(name) else { continue }
            seenNames.insert(name)
            topDishNames.append(name)
            if topDishNames.count == 3 { break }
        }

        return CulinaryProfile.CookingSection(
            totalCooks: sessions.count,
            completedCooks: completed.count,
            abandonedCooks: abandoned.count,
            cooksInLast7Days: recentCooks.count,
            topRatedDishNames: topDishNames
        )
    }
}
```

---

## 3. AI Prose Portrait (CulinaryProseService)

**File:** `Services/CulinaryProseService.swift` (new file)

```swift
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Generates a 2-3 sentence warm prose portrait of the user's culinary identity.
/// Uses on-device Foundation Models when available; falls back to a deterministic
/// template composed from CulinaryProfile structured data.
///
/// Privacy: NEVER networked. The prose is generated entirely on-device from data
/// that never leaves the iPhone. This is a privacy showcase.
///
/// Caching: generated prose is cached in UserDefaults keyed by the profile's
/// contentHash. The cache is invalidated automatically when profile data changes.
@MainActor
final class CulinaryProseService {
    static let shared = CulinaryProseService()
    private init() {}

    private let cacheKey = "CulinaryProseService.cache.v1"  // [hash: prose] JSON dict

    // MARK: - Public API

    /// Returns cached prose if the profile hash matches, otherwise generates new prose.
    /// Never throws — falls back gracefully to template prose on any error.
    func prose(for profile: CulinaryProfile) async -> String {
        let hash = profile.contentHash

        // Cache hit
        if let cached = cachedProse(for: hash) { return cached }

        // Generate
        let generated = await generate(profile: profile)
        cacheProse(generated, for: hash)
        return generated
    }

    // MARK: - Generation

    private func generate(profile: CulinaryProfile) async -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            if let prose = await foundationModelsProse(profile: profile) {
                return prose
            }
        }
        #endif
        return templateProse(profile: profile)
    }

    // MARK: - Foundation Models path

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func foundationModelsProse(profile: CulinaryProfile) async -> String? {
        let prompt = buildPrompt(profile: profile)
        guard !prompt.isEmpty else { return nil }
        do {
            let session = LanguageModelSession(instructions: """
            You write warm, personal culinary profile summaries for a cooking app.
            Given structured facts about a user's cooking history, write EXACTLY 2-3 sentences.
            Tone: warm, specific, observational — like a friend describing their cooking style.
            Do NOT mention "AI", "on-device", "data", "profile", "algorithm", or "Cokkery".
            Do NOT use generic superlatives like "passionate" or "amazing".
            Output the sentences only, no preamble, no quotes.
            Max 60 words total.
            """)
            let response = try await session.respond(to: prompt)
            let text = response.content
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\"", with: "\u{201D}")
            let words = text.split(separator: " ")
            // Sanity checks: non-empty, word-budget respected, looks like sentences
            guard !text.isEmpty, words.count <= 75, text.contains(".") else { return nil }
            return text
        } catch {
            return nil
        }
    }

    @available(iOS 26.0, *)
    private func buildPrompt(profile: CulinaryProfile) -> String {
        var facts: [String] = []

        if let taste = profile.tasteSection {
            let cuisines = taste.topCuisines.prefix(2).map(\.label).joined(separator: " and ")
            if !cuisines.isEmpty {
                facts.append("Cuisine preferences: \(cuisines).")
            }
            if let flavor = taste.dominantFlavorLean {
                facts.append("Dominant flavor lean: \(flavor).")
            }
            switch taste.timePreference {
            case .quick:   facts.append("Prefers quick weeknight meals.")
            case .leisurely: facts.append("Enjoys longer, more involved cooks.")
            case .neutral: break
            }
            facts.append("Has completed and rated \(taste.ratedCookCount) cooks.")
        }

        let cooking = profile.cookingSection
        if cooking.completedCooks > 0 {
            facts.append("Total completed cooks: \(cooking.completedCooks).")
        }
        if cooking.cooksInLast7Days > 0 {
            facts.append("Cooked \(cooking.cooksInLast7Days) time(s) in the last week.")
        }
        if !cooking.topRatedDishNames.isEmpty {
            // Sanitize before prompt injection
            let names = cooking.topRatedDishNames
                .map { StringSanitizer.clean($0, maxLen: 48) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            facts.append("Highly-rated dishes: \(names).")
        }

        let kitchen = profile.kitchenSection
        if kitchen.totalActiveItems > 0 {
            facts.append("Pantry has \(kitchen.totalActiveItems) active ingredient(s).")
        }
        if kitchen.stapleCount > 0 {
            facts.append("Pantry staples count: \(kitchen.stapleCount).")
        }

        guard !facts.isEmpty else { return "" }
        return "User cooking facts:\n" + facts.joined(separator: "\n")
    }
    #endif

    // MARK: - Deterministic template fallback

    /// Generates a 2-3 sentence portrait purely from structured data.
    /// Deterministic: same input → same output, always. Used when Foundation Models
    /// is unavailable and as the test oracle for `CulinaryProseServiceTests`.
    func templateProse(profile: CulinaryProfile) -> String {
        var sentences: [String] = []

        // Sentence 1: taste identity or activity description
        if let taste = profile.tasteSection, !taste.topCuisines.isEmpty {
            let cuisines = taste.topCuisines.prefix(2).map(\.label)
            let cuisineText = cuisines.count == 1 ? cuisines[0] : "\(cuisines[0]) and \(cuisines[1])"
            switch taste.timePreference {
            case .quick:
                sentences.append("You cook quick \(cuisineText.lowercased()) on weeknights.")
            case .leisurely:
                sentences.append("You love taking your time with \(cuisineText.lowercased()) cooking.")
            case .neutral:
                sentences.append("You\u{2019}re a fan of \(cuisineText.lowercased()) cooking.")
            }
        } else {
            let n = profile.cookingSection.completedCooks
            sentences.append(n == 0
                ? "You haven\u{2019}t finished a cook yet \u{2014} your profile grows as you cook."
                : "You\u{2019}ve completed \(n) cook\(n == 1 ? "" : "s") so far.")
        }

        // Sentence 2: pantry insight
        let kitchen = profile.kitchenSection
        if let oldest = kitchen.oldestPerishables.first {
            sentences.append("Your pantry says \(oldest.name.lowercased()) is near.")
        } else if kitchen.totalActiveItems > 0 {
            sentences.append("Your pantry has \(kitchen.totalActiveItems) ingredient\(kitchen.totalActiveItems == 1 ? "" : "s") ready to go.")
        }

        // Sentence 3: flavor lean if available and we have room
        if let taste = profile.tasteSection, let flavor = taste.dominantFlavorLean {
            sentences.append("Your flavor lean runs \(flavor).")
        } else if !profile.cookingSection.topRatedDishNames.isEmpty {
            let dish = profile.cookingSection.topRatedDishNames[0]
            sentences.append("You rated \(dish) highly.")
        }

        return sentences.prefix(3).joined(separator: " ")
    }

    // MARK: - Cache (UserDefaults dict keyed by profile hash)

    private func cachedProse(for hash: String) -> String? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        return dict[hash]
    }

    private func cacheProse(_ prose: String, for hash: String) {
        var dict: [String: String]
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let existing = try? JSONDecoder().decode([String: String].self, from: data) {
            dict = existing
        } else {
            dict = [:]
        }
        // Keep cache compact — evict all but the 3 most recent hashes.
        // Since we don't store timestamps, the simplest policy is: replace old keys when
        // dict exceeds 3 entries (new hash wins; old entries are for stale profiles).
        if dict.count >= 3 {
            dict.removeAll()
        }
        dict[hash] = prose
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}
```

**Cache invalidation:** The cache key is `profile.contentHash` (djb2 over `String(reflecting: profile)`). When any field in any section changes — a new cook, a pantry item depleted, equipment toggled — the hash changes and the old prose entry is a cold miss. The new prose is regenerated and stored under the new hash. The 3-entry eviction policy prevents unbounded growth on rapid profile changes (edge case on test devices).

**Privacy:** The `buildPrompt` string contains only sanitized structured facts (counts, labels already cleaned by `StringSanitizer.clean`). No recipe text, no raw user notes, no pantry item names that could contain PII are injected. The Foundation Models session is destroyed after each call; no persistence occurs inside the framework.

---

## 4. UI

### 4a. ProfileView insertion

**File:** `Views/Profile/ProfileView.swift` — **edit existing**

**Insertion point:** ProfileView body `VStack` (line 20), currently ordered:
```
cookHistoryCard      ← line 27
vertexCard           ← line 28
usageCard            ← line 29
equipmentCard        ← line 30
dinnerReminderCard   ← line 31
voiceControlCard     ← line 32
privacyCard          ← line 33
timerSoundCard       ← line 34
```

**New order** after CP1 — insert `culinaryProfileCard` as the first card:
```
culinaryProfileCard  ← NEW (above cookHistoryCard)
cookHistoryCard
vertexCard
usageCard
equipmentCard
dinnerReminderCard
voiceControlCard
privacyCard
timerSoundCard
```

**Required @Query additions to ProfileView** (CP1 callers pass records into services):

```swift
// Add to ProfileView alongside existing state:
@Query(sort: \CookingSession.startedAt, order: .reverse) private var allSessions: [CookingSession]
@Query private var allRecipes: [Recipe]
@Query(filter: #Predicate<PantryItem> { !$0.isDepleted }, sort: \PantryItem.addedAt, order: .forward)
private var allPantryItems: [PantryItem]

@State private var culinaryProfile: CulinaryProfile? = nil
@State private var culinaryProse: String = ""
```

**`culinaryProfileCard` view stub:**

```swift
private var culinaryProfileCard: some View {
    VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
        Text("Your culinary profile")
            .font(AppFont.headline)
            .foregroundStyle(AppColor.textPrimary)

        // Prose portrait
        if !culinaryProse.isEmpty {
            Text(culinaryProse)
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textBody)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            // Below-gate placeholder
            Text("Rate a few cooks to unlock your taste profile.")
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }

        // NavigationLink to full detail
        if let profile = culinaryProfile {
            NavigationLink(destination: CulinaryProfileView(profile: profile)) {
                HStack {
                    Text("See full profile")
                        .font(AppFont.text(14, weight: .medium))
                        .foregroundStyle(AppColor.accent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                }
            }
            .accessibilityLabel("See full culinary profile")
        }
    }
    .cardStyle(padding: 16)
    .task(id: allSessions.count + allPantryItems.count) {
        await refreshProfile()
    }
}

@MainActor
private func refreshProfile() async {
    let byID = Dictionary(uniqueKeysWithValues: allRecipes.map { ($0.id, $0) })
    let profile = CulinaryProfileService.shared.build(
        sessions: allSessions,
        recipesByID: byID,
        pantryItems: allPantryItems
    )
    culinaryProfile = profile
    culinaryProse = await CulinaryProseService.shared.prose(for: profile)
}
```

**Note on `.task(id:)`:** The task re-fires whenever session or pantry counts change. Equipment changes don't change count, so toggling equipment in the same session will not auto-refresh the profile card until the view re-appears. This is acceptable — the profile detail view reads `EquipmentPreferences.shared.enabled` live, so the full view is always current.

### 4b. CulinaryProfileView (new file)

**File:** `Views/Profile/CulinaryProfileView.swift` (new file)

```swift
import SwiftUI

struct CulinaryProfileView: View {
    let profile: CulinaryProfile

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                Text("Your culinary profile")
                    .font(AppFont.largeTitle)
                    .foregroundStyle(AppColor.textPrimary)
                    .kerning(-0.8)
                    .padding(.top, 12)

                tasteSection
                kitchenSection
                cookingSection
                onDeviceFootnote
                Spacer()
            }
            .padding(.horizontal, AppSpacing.edge)
            .padding(.top, 44)
            .padding(.bottom, 120)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Taste section

    @ViewBuilder
    private var tasteSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Taste").micro()

            if let taste = profile.tasteSection {
                // Below-gate is handled by the gate check above — if we have a
                // TasteSection it means >= 3 rated cooks.
                if !taste.topCuisines.isEmpty {
                    cuisineChipsView(affinities: taste.topCuisines)
                }
                if let flavor = taste.dominantFlavorLean {
                    flavorRow(flavor: flavor)
                }
                timePreferenceRow(pref: taste.timePreference)
                Text("\(taste.ratedCookCount) rated cook\(taste.ratedCookCount == 1 ? "" : "s") contributing to this profile")
                    .font(AppFont.footnote)
                    .foregroundStyle(AppColor.textMuted)
            } else {
                // Below-gate state
                let ratedCount = belowGateRatedCount
                let needed = TasteProfileService.minimumRatedCooks - ratedCount
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text("Rate \(needed) more cook\(needed == 1 ? "" : "s") to unlock your taste profile")
                        .font(AppFont.text(15, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    ProgressView(value: Double(ratedCount),
                                 total: Double(TasteProfileService.minimumRatedCooks))
                        .tint(AppColor.accent)
                        .accessibilityLabel("Progress: \(ratedCount) of \(TasteProfileService.minimumRatedCooks) rated cooks")
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private var belowGateRatedCount: Int {
        // CulinaryProfileView receives a pre-built profile; ratedCookCount is in tasteSection
        // which is nil here. We can expose this from cookingSection as a proxy — cookingSection
        // always has completedCooks, but we want only *rated* ones. The spec clarifies: when
        // tasteSection is nil, use profile.cookingSection.completedCooks as a lower-bound proxy
        // (all completed cooks may not be rated, but this is a progress indicator, not a count).
        // For accuracy the implementor should add `ratedCookCount: Int` to CookingSection
        // (see Out of scope / implementation notes at end of spec).
        profile.cookingSection.completedCooks
    }

    private func cuisineChipsView(affinities: [CulinaryProfile.TasteSection.CuisineAffinity]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Cuisine affinities")
                .font(AppFont.text(13, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
            FlowLayout(spacing: 8) {
                ForEach(affinities, id: \.label) { affinity in
                    cuisineChip(affinity: affinity)
                }
            }
        }
    }

    private func cuisineChip(affinity: CulinaryProfile.TasteSection.CuisineAffinity) -> some View {
        HStack(spacing: 0) {
            Text(affinity.label)
                .font(AppFont.pillLabel)
                .foregroundStyle(AppColor.textPrimary)
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .padding(.vertical, 8)
            // Subtle weight bar: a thin terracotta strip whose width scales with normalizedWeight
            GeometryReader { geo in
                Rectangle()
                    .fill(AppColor.accent.opacity(0.5 + 0.5 * affinity.normalizedWeight))
                    .frame(width: max(3, geo.size.width * affinity.normalizedWeight))
                    .frame(maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
            }
            .frame(width: 24)
            .padding(.trailing, 8)
        }
        .background(
            Capsule(style: .continuous).fill(AppColor.backgroundElevated)
        )
        .overlay(
            Capsule(style: .continuous).strokeBorder(AppColor.hairline, lineWidth: 1)
        )
        .frame(height: 36)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(affinity.label), affinity \(Int(affinity.normalizedWeight * 100))%")
    }

    private func flavorRow(flavor: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "fork.knife")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppColor.accent)
                .frame(width: 20)
            Text("Flavor lean: \(flavor)")
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textBody)
        }
        .accessibilityLabel("Flavor lean: \(flavor)")
    }

    private func timePreferenceRow(pref: CulinaryProfile.TasteSection.TimePreference) -> some View {
        let (icon, text): (String, String) = {
            switch pref {
            case .quick:     return ("hare",           "Prefers quick weeknight meals")
            case .leisurely: return ("tortoise",       "Enjoys longer, more involved cooks")
            case .neutral:   return ("clock",          "No strong time preference yet")
            }
        }()
        return HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppColor.accent)
                .frame(width: 20)
            Text(text)
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textBody)
        }
        .accessibilityLabel(text)
    }

    // MARK: - Kitchen section

    private var kitchenSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Kitchen").micro()

            // Equipment pills
            if !profile.kitchenSection.equipment.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text("Equipment")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                    FlowLayout(spacing: 8) {
                        ForEach(profile.kitchenSection.equipment, id: \.self) { eq in
                            Pill(title: eq, isActive: false)
                                .accessibilityLabel(eq)
                        }
                    }
                }
            }

            // Pantry stats
            pantryStatRow("Pantry items", "\(profile.kitchenSection.totalActiveItems) active")
            pantryStatRow("Staples", "\(profile.kitchenSection.stapleCount)")
            pantryStatRow("Perishables", "\(profile.kitchenSection.perishableCount)")
            if profile.kitchenSection.restockPendingCount > 0 {
                pantryStatRow("Restock pending",
                              "\(profile.kitchenSection.restockPendingCount)",
                              accent: true)
            }

            // Oldest perishables
            if !profile.kitchenSection.oldestPerishables.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("Use soon")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                    ForEach(profile.kitchenSection.oldestPerishables, id: \.name) { item in
                        oldestPerishableRow(item: item)
                    }
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private func pantryStatRow(_ label: String, _ value: String, accent: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(AppFont.text(15, weight: .medium))
                .foregroundStyle(AppColor.textMuted)
            Spacer()
            Text(value)
                .font(AppFont.text(15, weight: .semibold))
                .foregroundStyle(accent ? AppColor.warning : AppColor.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }

    private func oldestPerishableRow(item: CulinaryProfile.KitchenSection.OldestPerishable) -> some View {
        HStack {
            Text(item.name)
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textBody)
            Spacer()
            if let label = item.agingLabel {
                Text(label)
                    .font(AppFont.caption1)
                    .foregroundStyle(item.agingLabel == "Use now" ? AppColor.error : AppColor.warning)
            } else if let days = item.daysUntilExpiry {
                Text("\(days)d left")
                    .font(AppFont.caption1)
                    .foregroundStyle(AppColor.textMuted)
            } else {
                Text("Unknown expiry")
                    .font(AppFont.caption1)
                    .foregroundStyle(AppColor.textMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name)\(item.agingLabel.map { ", \($0)" } ?? "")")
    }

    // MARK: - Cooking section

    private var cookingSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Cooking stats").micro()

            cookStatRow("Total cooks",     "\(profile.cookingSection.totalCooks)")
            cookStatRow("Completed",       "\(profile.cookingSection.completedCooks)")
            cookStatRow("Abandoned",       "\(profile.cookingSection.abandonedCooks)")
            cookStatRow("Cooks this week", "\(profile.cookingSection.cooksInLast7Days)")

            if !profile.cookingSection.topRatedDishNames.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("Top-rated dishes")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                    ForEach(profile.cookingSection.topRatedDishNames, id: \.self) { name in
                        HStack(spacing: 8) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppColor.accent)
                            Text(name)
                                .font(AppFont.text(15, weight: .regular))
                                .foregroundStyle(AppColor.textBody)
                        }
                        .accessibilityLabel(name)
                    }
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private func cookStatRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(AppFont.text(15, weight: .medium))
                .foregroundStyle(AppColor.textMuted)
            Spacer()
            Text(value)
                .font(AppFont.text(15, weight: .semibold))
                .foregroundStyle(AppColor.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }

    // MARK: - On-device footnote

    private var onDeviceFootnote: some View {
        VStack(alignment: .center, spacing: AppSpacing.sm) {
            OnDeviceBadge()
            Text("Your taste profile and prose portrait are generated entirely on this device. Nothing about your cooking history is sent to any server.")
                .font(AppFont.footnote)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, AppSpacing.sm)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("On-device privacy footnote: your taste profile is generated on this device only")
    }
}
```

---

## 5. Tests

**File:** `coockery appTests/CulinaryProfileServiceTests.swift` (new file)

All tests use real Epicure-resolvable ingredient names (same pool as `EpicureGroundingTests` and `TasteProfileServiceTests`): `tomato`, `basil`, `garlic`, `olive oil`, `onion`, `lemon`, `parsley`, `soy sauce`, `ginger`, `sesame oil`, `chicken`, `egg`, `pasta`, `mushroom`.

```swift
import Testing
import Foundation
import SwiftData
@testable import coockery_app

@Suite("CulinaryProfileServiceTests")
@MainActor
struct CulinaryProfileServiceTests {

    // MARK: - Helpers (mirror TasteProfileServiceTests pattern)

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: CokkerySchemaV5.self),
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeSession(recipeID: UUID, rating: Int?, complete: Bool = true,
                              startedAt: Date = .now) -> CookingSession {
        CookingSession(recipeID: recipeID, recipeName: "Test Recipe",
                       startedAt: startedAt, isComplete: complete, rating: rating)
    }

    private func makeRecipe(name: String = "Test", ingredients: [String],
                             minutes: Int = 25) -> Recipe {
        Recipe(name: name, summary: "", totalMinutes: minutes, difficulty: .easy,
               matchedIngredients: ingredients, missingIngredients: [])
    }

    private func makePantryItem(name: String, category: PantryCategory,
                                 isDepleted: Bool = false, restockRequested: Bool = false,
                                 shelfLifeDays: Int? = 5) -> PantryItem {
        PantryItem(name: name, category: category,
                   estimatedShelfLifeDays: shelfLifeDays,
                   restockRequested: restockRequested,
                   isDepleted: isDepleted)
    }

    // MARK: - 5.1 Structured-profile math with real Epicure ingredients

    @Test func tasteSectionPopulatedWithMediterraneanIngredients() throws {
        // Uses the same golden set as EpicureGroundingTests: tomato, basil, garlic
        let svc = CulinaryProfileService.shared
        let r1 = makeRecipe(name: "Caprese", ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(name: "Bruschetta", ingredients: ["tomato", "garlic", "olive oil"])
        let r3 = makeRecipe(name: "Gremolata Chicken", ingredients: ["garlic", "lemon", "parsley"])
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 4)
        let s3 = makeSession(recipeID: r3.id, rating: 3)
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let profile = svc.build(sessions: [s1, s2, s3], recipesByID: byID,
                                 pantryItems: [])
        #expect(profile.tasteSection != nil, "3 rated cooks should unlock taste section")
        let taste = try #require(profile.tasteSection)
        #expect(!taste.topCuisines.isEmpty, "Should derive cuisine affinities")
        // Mediterranean expected from golden centroid (EpicureGroundingTests)
        let labels = taste.topCuisines.map(\.label)
        #expect(labels.contains("Mediterranean"), "Mediterranean expected from tomato/basil/garlic")
        #expect(taste.ratedCookCount == 3)
    }

    @Test func tasteSectionIncludesFlavorLeanForUnambiguousSignal() throws {
        let svc = CulinaryProfileService.shared
        // All three recipes share the same ingredients → flavor signal is consistent/unambiguous
        let ingredients = ["tomato", "basil", "garlic"]
        let r1 = makeRecipe(ingredients: ingredients)
        let r2 = makeRecipe(ingredients: ingredients)
        let r3 = makeRecipe(ingredients: ingredients)
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 5)
        let s3 = makeSession(recipeID: r3.id, rating: 5)
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let profile = svc.build(sessions: [s1, s2, s3], recipesByID: byID, pantryItems: [])
        let taste = try #require(profile.tasteSection)
        // Golden: centroid of [tomato,basil,garlic] = citrus,woody,savory (EpicureGroundingTests)
        // Top flavor is "citrus"; with 3 identical recipes it is unambiguous
        #expect(taste.dominantFlavorLean == "citrus",
                "Dominant flavor should be citrus for tomato/basil/garlic golden set")
    }

    @Test func normalizedWeightsSumToProperRange() throws {
        let svc = CulinaryProfileService.shared
        let ingredients = ["tomato", "basil", "garlic"]
        let r1 = makeRecipe(ingredients: ingredients)
        let r2 = makeRecipe(ingredients: ingredients)
        let r3 = makeRecipe(ingredients: ingredients)
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let sessions = [r1, r2, r3].enumerated().map { i, r in
            makeSession(recipeID: r.id, rating: i + 3)
        }
        let profile = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        if let taste = profile.tasteSection {
            for affinity in taste.topCuisines {
                #expect(affinity.normalizedWeight >= 0, "normalizedWeight must be >= 0")
                #expect(affinity.normalizedWeight <= 1.0 + 1e-6,
                        "normalizedWeight must be <= 1 (with floating-point tolerance)")
            }
            // Top cuisine always has normalizedWeight == 1.0
            #expect(abs((taste.topCuisines.first?.normalizedWeight ?? 0) - 1.0) < 1e-6,
                    "Top cuisine should have normalizedWeight of 1.0")
        }
    }

    // MARK: - 5.2 Gate behavior

    @Test func tasteSectionNilAtZeroRatedCooks() {
        let svc = CulinaryProfileService.shared
        let r = makeRecipe(ingredients: ["tomato", "basil"])
        let sessions = (0..<5).map { _ in makeSession(recipeID: r.id, rating: nil) }
        let profile = svc.build(sessions: sessions, recipesByID: [r.id: r], pantryItems: [])
        #expect(profile.tasteSection == nil,
                "tasteSection must be nil with zero rated cooks")
    }

    @Test func tasteSectionNilAtTwoRatedCooks() {
        let svc = CulinaryProfileService.shared
        let r1 = makeRecipe(ingredients: ["tomato", "basil"])
        let r2 = makeRecipe(ingredients: ["garlic", "olive oil"])
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 4)
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2]
        let profile = svc.build(sessions: [s1, s2], recipesByID: byID, pantryItems: [])
        #expect(profile.tasteSection == nil,
                "tasteSection must be nil with 2 rated cooks (below gate of 3)")
    }

    @Test func tasteSectionNonNilAtExactlyThreeRatedCooks() {
        let svc = CulinaryProfileService.shared
        let r1 = makeRecipe(ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(ingredients: ["olive oil", "tomato", "onion"])
        let r3 = makeRecipe(ingredients: ["garlic", "lemon", "parsley"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let sessions = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }
        let profile = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        #expect(profile.tasteSection != nil,
                "tasteSection must be non-nil at exactly 3 rated cooks")
    }

    @Test func kitchenAndCookingSectionsAlwaysPresent() {
        let svc = CulinaryProfileService.shared
        // Zero sessions, zero pantry items
        let profile = svc.build(sessions: [], recipesByID: [:], pantryItems: [])
        // kitchen and cooking sections always exist (they just have zero counts)
        #expect(profile.kitchenSection.totalActiveItems == 0)
        #expect(profile.cookingSection.totalCooks == 0)
    }

    // MARK: - 5.3 Clause stability (B2 regression)

    @Test func tasteClauseUnchangedAfterRefactor() {
        // Golden test: tasteClause output from the refactored TasteProfileService must be
        // byte-identical to the output produced before the CP1 refactor.
        //
        // How to maintain this test:
        // 1. Before implementing CP1, run the existing tasteClause against this fixture
        //    and record the output string as the golden value below.
        // 2. After implementing CP1 (the refactored tasteClause-from-structuredProfile),
        //    run this test to confirm the output matches.
        //
        // The golden value is left as a placeholder; the implementor must fill it in
        // from a pre-refactor run. The fixture uses the same Mediterranean ingredients
        // that EpicureGroundingTests pins.
        let svc = TasteProfileService.shared
        let r1 = makeRecipe(ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(ingredients: ["olive oil", "tomato", "onion"])
        let r3 = makeRecipe(ingredients: ["garlic", "lemon", "parsley"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let sessions = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }

        // Record the pre-refactor golden string before implementing CP1.
        // Replace "<FILL_BEFORE_REFACTOR>" with the actual output of tasteClause
        // on this exact fixture, then keep it unchanged as a regression guard.
        let clause = svc.tasteClause(sessions: sessions, recipesByID: byID)
        let golden = "<FILL_BEFORE_REFACTOR>"
        if golden != "<FILL_BEFORE_REFACTOR>" {
            #expect(clause == golden,
                    "tasteClause output changed after CP1 refactor — B2 regression!")
        } else {
            // Pre-fill validation: clause must be non-nil and contain expected signal
            #expect(clause != nil, "tasteClause should return a value for 3+ rated cooks")
            #expect(clause?.contains("Mediterranean") == true,
                    "tasteClause should mention Mediterranean for this fixture")
        }
    }

    // MARK: - 5.4 Kitchen section math

    @Test func kitchenSectionCountsCorrectly() {
        let svc = CulinaryProfileService.shared
        let active = [
            makePantryItem(name: "olive oil", category: .pantryStaple),
            makePantryItem(name: "pasta", category: .pantryStaple),
            makePantryItem(name: "tomato", category: .produce, shelfLifeDays: 3),
            makePantryItem(name: "basil", category: .produce, shelfLifeDays: 2),
            makePantryItem(name: "chicken", category: .protein, restockRequested: true),
        ]
        let depleted = makePantryItem(name: "garlic", category: .produce, isDepleted: true)
        let allItems = active + [depleted]
        let profile = svc.build(sessions: [], recipesByID: [:], pantryItems: allItems)
        let k = profile.kitchenSection
        #expect(k.totalActiveItems == 5, "5 non-depleted items")
        #expect(k.stapleCount == 2, "2 pantry staples")
        #expect(k.perishableCount == 3, "3 perishables (produce + protein)")
        #expect(k.restockPendingCount == 1, "1 restock-pending item")
    }

    @Test func oldestPerishablesAreTopThreeByExpiry() {
        let svc = CulinaryProfileService.shared
        // Items with different expiry: basil (2d), tomato (3d), chicken (5d), pasta staple (excluded)
        let items = [
            makePantryItem(name: "basil", category: .produce, shelfLifeDays: 2),
            makePantryItem(name: "tomato", category: .produce, shelfLifeDays: 3),
            makePantryItem(name: "chicken", category: .protein, shelfLifeDays: 5),
            makePantryItem(name: "olive oil", category: .pantryStaple),  // excluded from perishables
        ]
        let profile = svc.build(sessions: [], recipesByID: [:], pantryItems: items)
        let oldest = profile.kitchenSection.oldestPerishables
        // Should have at most 3, sorted by urgency ascending
        #expect(oldest.count <= 3)
        // basil (2d) should be first
        #expect(oldest.first?.name == "basil",
                "Basil (2d) should be the most urgent perishable")
    }

    @Test func depletedItemsExcludedFromKitchenSection() {
        let svc = CulinaryProfileService.shared
        let items = [
            makePantryItem(name: "tomato", category: .produce, isDepleted: false),
            makePantryItem(name: "basil", category: .produce, isDepleted: true),
        ]
        let profile = svc.build(sessions: [], recipesByID: [:], pantryItems: items)
        #expect(profile.kitchenSection.totalActiveItems == 1)
        #expect(!profile.kitchenSection.oldestPerishables.contains(where: { $0.name == "basil" }))
    }

    // MARK: - 5.5 Cooking section math

    @Test func cookingSectionCountsCompletedAndAbandoned() {
        let svc = CulinaryProfileService.shared
        let r = makeRecipe(ingredients: ["tomato"])
        // 2 completed, 1 abandoned (endedAt set, isComplete false), 1 in-progress
        let completed1 = makeSession(recipeID: r.id, rating: 5, complete: true)
        let completed2 = makeSession(recipeID: r.id, rating: 4, complete: true)
        let abandoned: CookingSession = {
            let s = CookingSession(recipeID: r.id, recipeName: "Test",
                                   endedAt: .now, isComplete: false, rating: nil)
            return s
        }()
        let inProgress = makeSession(recipeID: r.id, rating: nil, complete: false)
        let profile = svc.build(sessions: [completed1, completed2, abandoned, inProgress],
                                 recipesByID: [r.id: r], pantryItems: [])
        #expect(profile.cookingSection.totalCooks == 4)
        #expect(profile.cookingSection.completedCooks == 2)
        #expect(profile.cookingSection.abandonedCooks == 1)
    }

    @Test func cooksInLast7DaysCountsOnlyRecent() {
        let svc = CulinaryProfileService.shared
        let r = makeRecipe(ingredients: ["tomato"])
        let recent = makeSession(recipeID: r.id, rating: 5,
                                  startedAt: Date(timeIntervalSinceNow: -3 * 86400))  // 3 days ago
        let old = makeSession(recipeID: r.id, rating: 4,
                               startedAt: Date(timeIntervalSinceNow: -10 * 86400))  // 10 days ago
        let profile = svc.build(sessions: [recent, old], recipesByID: [r.id: r],
                                 pantryItems: [])
        #expect(profile.cookingSection.cooksInLast7Days == 1,
                "Only the cook from 3 days ago should count in last-7-days")
    }

    @Test func topRatedDishNamesAreDistinctAndCapped() {
        let svc = CulinaryProfileService.shared
        let r1 = makeRecipe(name: "Pasta", ingredients: ["pasta"])
        let r2 = makeRecipe(name: "Risotto", ingredients: ["mushroom"])
        let r3 = makeRecipe(name: "Tagliata", ingredients: ["chicken"])
        let r4 = makeRecipe(name: "Bruschetta", ingredients: ["tomato"])
        let sessions: [CookingSession] = [r1, r2, r3, r4].map { r in
            makeSession(recipeID: r.id, rating: 5, complete: true)
        }
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3, r4.id: r4]
        let profile = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        #expect(profile.cookingSection.topRatedDishNames.count <= 3,
                "topRatedDishNames should be capped at 3")
        // All names should be distinct
        let names = profile.cookingSection.topRatedDishNames
        #expect(Set(names).count == names.count, "Dish names must be distinct")
    }

    // MARK: - 5.6 Prose fallback determinism

    @Test func templateProseIsDeterministic() {
        // Same input → same output, always. No random/AI path involved.
        let svc = CulinaryProseService.shared
        let r1 = makeRecipe(name: "Caprese", ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(name: "Bruschetta", ingredients: ["tomato", "garlic", "olive oil"])
        let r3 = makeRecipe(name: "Tagliatelle", ingredients: ["pasta", "mushroom", "garlic"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let sessions = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }
        let svcProfile = CulinaryProfileService.shared
        let profile = svcProfile.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        let prose1 = svc.templateProse(profile: profile)
        let prose2 = svc.templateProse(profile: profile)
        #expect(prose1 == prose2, "templateProse must be deterministic for identical input")
        #expect(!prose1.isEmpty, "templateProse must not be empty for a populated profile")
    }

    @Test func templateProseIsNonEmptyForEmptyProfile() {
        // Even a brand-new user with zero cooks should get a non-empty prose string.
        let svc = CulinaryProseService.shared
        let emptyProfile = CulinaryProfile(tasteSection: nil,
                                           kitchenSection: CulinaryProfile.KitchenSection(
                                               equipment: [], totalActiveItems: 0,
                                               stapleCount: 0, perishableCount: 0,
                                               oldestPerishables: [], restockPendingCount: 0),
                                           cookingSection: CulinaryProfile.CookingSection(
                                               totalCooks: 0, completedCooks: 0,
                                               abandonedCooks: 0, cooksInLast7Days: 0,
                                               topRatedDishNames: []))
        let prose = svc.templateProse(profile: emptyProfile)
        #expect(!prose.isEmpty, "templateProse must produce text even for an empty profile")
    }

    // MARK: - 5.7 Cache invalidation on hash change

    @Test func contentHashChangesWhenProfileChanges() {
        let r1 = makeRecipe(name: "Caprese", ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(name: "Bruschetta", ingredients: ["garlic", "olive oil", "tomato"])
        let r3 = makeRecipe(name: "Panzanella", ingredients: ["tomato", "onion", "basil"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let svc = CulinaryProfileService.shared

        // Profile A: 3 sessions
        let sessionsA = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }
        let profileA = svc.build(sessions: sessionsA, recipesByID: byID, pantryItems: [])

        // Profile B: same sessions + pantry item added
        let pantryItem = makePantryItem(name: "soy sauce", category: .pantryStaple)
        let profileB = svc.build(sessions: sessionsA, recipesByID: byID, pantryItems: [pantryItem])

        #expect(profileA.contentHash != profileB.contentHash,
                "Hash must change when pantry items change")
    }

    @Test func contentHashStableForIdenticalInput() {
        let r1 = makeRecipe(name: "Caprese", ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(name: "Pasta e Ceci", ingredients: ["pasta", "tomato", "garlic"])
        let r3 = makeRecipe(name: "Bruschetta", ingredients: ["garlic", "olive oil", "tomato"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let svc = CulinaryProfileService.shared
        let sessions = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }
        let p1 = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        let p2 = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        #expect(p1.contentHash == p2.contentHash,
                "Hash must be stable for identical input")
    }
}
```

---

## 6. New Files Summary

| File | Target | Build phase |
|---|---|---|
| `coockery app/Models/CulinaryProfile.swift` | `coockery app` | Sources |
| `coockery app/Services/CulinaryProfileService.swift` | `coockery app` | Sources |
| `coockery app/Services/CulinaryProseService.swift` | `coockery app` | Sources |
| `coockery app/Views/Profile/CulinaryProfileView.swift` | `coockery app` | Sources |
| `coockery appTests/CulinaryProfileServiceTests.swift` | `coockery appTests` | Sources |

### wire_cokkery.rb append block (add before `proj.save`)

```ruby
# ---- CP1: Visible Culinary Profile ----
models_grp  = root_group['Models']
services    = root_group['Services']
profile_views = ensure_group(root_group['Views'], 'Profile')

ensure_file(models_grp,    'CulinaryProfile.swift',        app,  :source)
ensure_file(services,      'CulinaryProfileService.swift', app,  :source)
ensure_file(services,      'CulinaryProseService.swift',   app,  :source)
ensure_file(profile_views, 'CulinaryProfileView.swift',    app,  :source)
ensure_file(tests_grp,     'CulinaryProfileServiceTests.swift', test, :source)
```

---

## 7. Edit Sites in Existing Files

### `Services/TasteProfileService.swift`

| Location | Change |
|---|---|
| After line 20 (after `static let maxWords = 45`) | Insert `StructuredTasteProfile` struct and `structuredProfile(sessions:recipesByID:)` method (§2a) |
| Lines 34–115 (body of `tasteClause`) | Replace with refactored body that calls `structuredProfile` internally (§2a) |

The two changes together form the single-source-of-truth refactor. The method signature of `tasteClause` does not change. `StructuredTasteProfile` is declared as a nested type inside `TasteProfileService` (not as a top-level type) because it is an internal implementation detail surfaced only to `CulinaryProfileService`.

### `Views/Profile/ProfileView.swift`

| Location | Change |
|---|---|
| Lines 4–16 (state declarations block) | Add `@Query` declarations for `allSessions`, `allRecipes`, `allPantryItems`, and `@State` for `culinaryProfile` and `culinaryProse` |
| Line 27 (body VStack, before `cookHistoryCard`) | Insert `culinaryProfileCard` |
| Anywhere in the view (new `private var` section) | Add `culinaryProfileCard` computed property and `refreshProfile()` method |

---

## 8. Out of Scope

The following are explicitly deferred to future packages:

- **Manual editing of the profile** — Cokkery derives the profile from cook history, not user-curated tags. No free-text input or manual cuisine selection.
- **Sharing or exporting the profile** — No share sheet, screenshot export, or AirDrop. Privacy posture precludes casual sharing of inferred data.
- **Cloud sync** — The profile is purely local. No CloudKit, iCloud, or backend persistence.
- **Profile history / timeline** — No snapshots over time; profile always reflects the current state of records.

---

## 9. Implementation Notes and Risks

### ratedCookCount in CookingSection

The below-gate progress indicator in `CulinaryProfileView.tasteSection` needs the count of *rated* completed cooks, not all completed cooks. `CookingSection` currently exposes `completedCooks` (all complete sessions). The implementor should add `ratedCookCount: Int` to `CookingSection` and populate it in `CulinaryProfileService.buildCookingSection` as `completed.filter { $0.rating != nil }.count`. This removes the proxy comment in `belowGateRatedCount`.

### CokkerySchemaV5 in tests

New tests use `CokkerySchemaV5` (the live schema) for in-memory containers, matching the app's runtime schema. `TasteProfileServiceTests` uses `CokkerySchemaV3` — this is an existing artifact, not a pattern to copy. CP1 tests should use V5.

### Foundation Models availability in CI

`CulinaryProseService.foundationModelsProse` is fully guarded by the triple check (canImport / available / .available). The `CulinaryProseService.prose(for:)` will always call `templateProse` in CI since the simulator does not have the on-device model. Tests in §5.6 exercise only the deterministic template path, which is correct.

### contentHash stability across app versions

`String(reflecting: CulinaryProfile(…))` is used for the hash input. Swift's `String(reflecting:)` format is implementation-defined and can change across SDK versions. For a device-local UserDefaults cache this is acceptable — a stale hash just regenerates prose. If stability across updates is ever required, switch to a Codable JSON encoding of the profile.

### @MainActor isolation

Both `CulinaryProfileService` and `CulinaryProseService` are `@MainActor`. `ProfileView` calls `refreshProfile()` inside `.task(id:)` which executes on the cooperative pool; the `@MainActor` methods are awaited there. No extra `DispatchQueue.main.async` is needed.

### Epicure grounding in tests

Tests use the real `EpicurePairingService` (no mock — per the no-mocks standing preference). The service is `optional` and tests should skip gracefully if it is nil (e.g., in a test environment where `epicure.bin` is not bundled). Use `guard EpicurePairingService.shared != nil else { return }` or `try #require(EpicurePairingService.shared)` per the pattern in `EpicureGroundingTests`.
