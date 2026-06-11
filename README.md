# Cokkery

A warm, fridge-to-table iOS cooking companion. Snap a photo of your ingredients, get AI-suggested recipes tuned to your kitchen and taste history, then cook hands-free with voice commands, auto-parsed timers, photo doneness checks, and a chat sous-chef. Every cook you rate quietly trains tomorrow's suggestions — all on-device.

Built entirely in native SwiftUI for iOS 26, against Gemini on Vertex AI.

---

## What it does

### Capture → Verify → Suggest

1. **Home** — A big terracotta "Cook" button over a warm animated mesh backdrop. A resume-cooking card appears whenever an incomplete session exists.
2. **Capture** — AVFoundation viewfinder with corner brackets, flash toggle, and a photo-library fallback. Images are downscaled to 1024 px and JPEG-compressed before the Vertex call.
3. **Ingredient verification** — Detected ingredients appear as editable chips (tap to edit inline, swipe to remove, add-field for manual entries). Chips group by category (Produce / Protein / Pantry) when count exceeds 5 via on-device `OnDeviceTextService`; low-confidence items are visually muted.
4. **Recipe chat** — A conversational full-screen flow returns 3–5 Gemini-suggested recipes ranked by match. Epicure on-device pairing scores ground every suggestion. Tap a card to open the full preview; the trust pill shows when Epicure grounding contributed.

### Cook → Hands-free

5. **Cooking mode** — One step at a time, animated card transitions, forward *and* back navigation. Steps with a cooking verb and a readable duration auto-offer a timer (regex + Foundation Models NER fallback). The screen-wake lock engages on entry and releases correctly on dismiss *and* on scene-background.
6. **Auto-timers** — `TimerService` is date-anchored so it survives backgrounding. Lock Screen notifications carry the step label. A Live Activity / Dynamic Island widget mirrors the running timer.
7. **Voice control** — Optional, opt-in. `SFSpeechRecognizer` with `requiresOnDeviceRecognition = true` (A12+ hardware). Commands: next step, previous step, start/pause/resume timer, read step, done. Medium-confidence commands (0.60–0.85) show a confirmation toast; low-confidence commands are silently ignored. Audio is discarded after command extraction — nothing is stored or sent.
8. **Doneness check** — Mid-step photo → Gemini verdict: green "Looks perfect", amber "Needs a little longer" (auto-extends timer), red "Looks overcooked" (advice + continue).
9. **Chat drawer** — Pull up at any time to ask "Substitute butter?" or "Why this step?" Replies stream word-by-word. Quick chips are generated from the current step context via `OnDeviceTextService`.

### Rate → Remember

10. **Completion** — Confetti, hero dish image, star rating (1–5) and optional cook notes captured at the celebration moment. "Share dish" exports the hero image and recipe name via the system share sheet.
11. **Taste memory** — After 3+ rated cooks, `TasteProfileService` builds an on-device flavour affinity map (Epicure cosine similarity over cuisine + flavour axes, weighted by rating). A ≤45-word clause is injected into subsequent recipe suggestions. No data leaves the device.
12. **History** — Searchable log of every session (name + notes). Completed sessions show a star rating; abandoned sessions show amber "Paused", not a misleading green "Done". Tapping a session whose recipe was deleted still opens a metadata sheet (name, date, notes) — no dead end.
13. **Saved / Favourites** — Heart a recipe from any surface; the heart state is consistent everywhere including the chat flow.

### Pantry → Shop → Plan

14. **Living pantry** — Manual add or camera bulk-add (up to 3 photos, deduped). Shelf-life heuristics by category (dairy 7 d, produce 5 d, meat 3 d, grains 365 d). Cook completion soft-depletes matching items — depleted items stay in history, never deleted. Items expiring within 3 days get a "Use soon" badge; up to 3 expiry notifications are scheduled (9 am local); the rest are badges only.
15. **Pantry-grounded suggestions** — `PantryService` builds a `pantryClause` sorted by ascending expiry ("Use these soon: chicken, spinach") that feeds `GeminiClient.suggestRecipes`. The 5 pm dinner nudge becomes ingredient-specific when pantry data exists.
16. **Shopping list** — `ShoppingStore` aggregates missing ingredients from planned meals and manual adds. "Export to Reminders" writes one `EKReminder` per item to a "Cokkery Shopping" list via EventKit.
17. **Dinner planner** — `DinnerPlanStore` holds a rolling 7-day window of planned dinners. "Generate week" fires a single user-initiated `gemini-3.1-flash-lite` call (temp 0.6) seeded from pantry + taste + recent history, logged to `UsageMeter`. The planning clause also flows back into daily suggestions so they gently vary from what's already scheduled.

---

## Architecture

### Stack

- **UI:** SwiftUI, iOS 26 deployment target. `TabView { Tab(...) }` with native Liquid Glass morphing tab bar. Four tabs: Home, Saved, History, Profile (Pantry and Dinner Planning live under Home).
- **State:** `@Observable` macro throughout. No Combine. View models and services are `@MainActor` singletons or per-view instances.
- **Persistence:** SwiftData with a versioned migration plan (see Schema section below).
- **AI:** Google Gemini via Vertex AI on the `global` endpoint — two models:
  - **`gemini-3.1-flash-image-preview`** — recipe-suggestion JSON and hero dish image generation.
  - **`gemini-3.1-flash-lite`** — ingredient detection, doneness check, streaming cooking chat, and the weekly dinner-plan call.
- **Auth:** `VertexAuth` — OAuth 2.0 service-account flow, JWT signed with `SecKeyCreateSignature` (RS256), tokens cached with their `expires_in` TTL.
- **On-device pairing:** `EpicurePairingService` — 2.2 MB `epicure.bin` (1790 ingredients × 300-dim L2-normalised Float32 embeddings) + `epicure_index.json`. Pure Accelerate dot-product math, no network. Optional singleton: if the resources are missing the service is `nil` and `EpicureGrounding` degrades silently.
- **On-device NER / text:** `OnDeviceTextService` — `FoundationModels` (iOS 26, availability-guarded). Used for ingredient categorisation and the `TimerParseService` NER fallback tier.

### Prompt composition

Every `GeminiClient` recipe method assembles its system instruction from `PromptBuilder` pure static functions:

| Fragment | Source |
|---|---|
| `stepSchemaJSON()` | Inline canonical JSON shape (verified by `PromptBuilderTests`) |
| `recipeRulesBlock()` | Step-count, timer, difficulty rules |
| `equipmentClause()` | `EquipmentPreferences` — user's kitchen appliances |
| `epicureGroundingClause(for:)` | `EpicureGrounding` — on-device flavour-pairing prose |
| `tasteClause(_:)` | `TasteProfileService` — on-device affinity clause (≥3 rated cooks gate) |
| `pantryClause(_:)` | `PantryService` — non-depleted items sorted by ascending expiry |
| `planningClause(_:)` | `DinnerPlanStore` — tonight's or tomorrow's scheduled dinner |

All user-supplied strings are passed through `StringSanitizer.clean(_:maxLen:)` before interpolation. The sanitizer: collapses newlines to spaces, replaces straight double-quotes with a typographic variant, strips injection trigger phrases, and hard-truncates at the supplied grapheme-cluster limit. Crucially it passes `"Shepherd's Pie"` through unchanged — apostrophes are preserved.

### SwiftData versioned schema

The store lives at `applicationSupportDirectory/default.store`. `AppEnvironment.modelContainer` uses a three-tier recovery strategy:

```
Tier 1  — normal migration via CokkeryMigrationPlan
Tier 2  — back up the corrupt store (main + WAL + SHM) to Documents, recreate
Tier 3  — last resort: fresh in-memory-only store (UserDefaults flag set so the UI can show a "Data reset" notice)
```

Migration plan and schema history:

| Version | Change |
|---|---|
| V1 | Initial: `Recipe`, `CookingStep`, `CookingSession`, `ChatMessage`, `Ingredient` |
| V2 | Drops `Ingredient`, `ChatMessage`, `CookingSession.chatHistory`, `Recipe.heroImageURL`; adds `heroImageData` (`.externalStorage`) |
| V3 | Adds `CookingSession.rating: Int?`, `CookingSession.notes: String?`, `Recipe.scalingFactor: Double` |
| V4 | Adds `PantryItem` (shelf-life, depletion tracking, restock flag) |
| V5 | Adds `CookingSession.chatTranscriptData: Data?` (compact JSON blob, last 50 in-cooking messages) |

All prior schema versions exist as **frozen nested `@Model` copies** inside their respective `CokkerySchemaVN` enums. This "frozen-copy pattern" is required because SwiftData's version-detection hashes the model graph at migration time — editing a frozen copy after its successor has shipped silently wipes the device store. V5 references the live top-level `@Model` classes directly; it must be frozen before V6 ships.

### Privacy — what stays on device vs. what goes to Vertex

| Data | Where it lives |
|---|---|
| Taste profile (ratings, cook notes, affinity scores) | On-device SwiftData + `TasteProfileService` computation only |
| Pantry inventory | On-device SwiftData only |
| Dinner plan | On-device `UserDefaults` (JSON) only |
| Voice commands | On-device `SFSpeechRecognizer` (A12+); audio discarded after extraction |
| Epicure flavour pairing | Bundled 2.2 MB model, on-device Accelerate only |
| Ingredient photos | Sent to Vertex AI for analysis; not stored server-side by the app |
| Recipe suggestions | Vertex AI; the system prompt may include an Epicure grounding clause and a taste/pantry clause — these are prose summaries, never raw personal records |
| Service-account credentials | iOS Keychain only; never in source |

---

## Building and running

### Requirements

- Xcode (iOS 26 SDK)
- An iOS 26 device or simulator
- A Google Cloud project with Vertex AI enabled and a service account that has the `Vertex AI User` role

### Xcode project notes

The `.xcodeproj` uses **explicit file references** — adding a `.swift` file to the filesystem does not automatically include it in the build. Use `wire_cokkery.rb` (xcodeproj Ruby gem) to wire new source files and test resources into the correct targets without hand-editing `project.pbxproj`. The gem is the only reliable path because Homebrew is currently broken on the macOS 26 beta and `xcodegen` cannot be installed.

Signing is automatic (`CODE_SIGN_STYLE: Automatic`). To build from the command line, pass your team ID:

```bash
xcodebuild build \
  -project "coockery app.xcodeproj" \
  -scheme "coockery app" \
  -destination 'generic/platform=iOS Simulator' \
  DEVELOPMENT_TEAM=RM42FV53FU \
  CODE_SIGN_IDENTITY="-"
```

To install and launch on the dev iPhone (UDID `00008150-001578403A61401C`):

```bash
xcodebuild archive \
  -project "coockery app.xcodeproj" \
  -scheme "coockery app" \
  -destination 'generic/platform=iOS' \
  DEVELOPMENT_TEAM=RM42FV53FU \
  -archivePath build/Cokkery.xcarchive
```

### Seeding Vertex AI credentials

The app reads a Google Cloud service-account JSON from the iOS Keychain. There are two ways to get it there:

**Option 1 — Bundle seed (personal-device convenience)**

Drop the service-account JSON into the project before building:

```bash
mkdir -p "coockery app/Resources/Credentials"
cp /path/to/your-sa.json \
   "coockery app/Resources/Credentials/vertex-service-account.json"
```

On first launch `AppEnvironment.applyBundleSeedIfNeeded` copies it into Keychain and never reads the bundle file again. All subsequent launches use Keychain only.

Warning: anyone with the `.ipa` can extract a bundled credential. Keep this build off TestFlight and the App Store.

**Option 2 — Paste via Settings (simulator or device)**

Build and launch normally. Open the Profile tab → Vertex AI card → paste the service-account JSON into the text area → tap Save.

On the Simulator you can pre-load the clipboard:

```bash
cat /path/to/your-sa.json | xcrun simctl pbcopy booted
```

**Option 3 — Debug launch argument (CI / UI tests)**

Pass `-CKDebugSeedSAJSONPath /path/to/sa.json` as a launch argument. `AppEnvironment` reads it in `#if DEBUG` and seeds Keychain before the first view appears, bypassing the clipboard permission prompt.

---

## Running tests

```bash
xcodebuild test \
  -project "coockery app.xcodeproj" \
  -scheme "coockery app" \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  DEVELOPMENT_TEAM=RM42FV53FU
```

### Testing philosophy — no mocks, real data

Tests that call Gemini use the **live `GeminiClient`** against the real Vertex endpoint. There is no `MockAIClient` in the app target. `TestSupport.swift` provides:

- `quickNetworkAvailable()` — checks that a Vertex service-account credential exists in Keychain and that `aiplatform.googleapis.com:443` is reachable. Tests annotated with `@Test(.enabled(if: quickNetworkAvailable()))` skip gracefully in CI and offline environments.
- `makeRealEnv()` — constructs a full `AppEnvironment` (auto-seeds from the bundled credential if present).
- `TestFixtures` — three real JPEG photos (`vegetables.jpg`, `pasta.jpg`, `eggs_and_veggies.jpg`) loaded from the test bundle's `TestFixtures` group. These are the actual images sent to Gemini in integration tests.

### Test coverage

| Suite | What it covers |
|---|---|
| `EpicureGroundingTests` | Golden pairing scores (tomato–basil ≈ 0.27, tomato–garlic ≈ 0.45), centroid flavours, plural resolution, grounding text format. Always runs; requires bundled `epicure.bin`. |
| `PromptBuilderTests` | Schema JSON contains `timerSeconds` + `requiresPhotoCheck`; clause assembly smoke tests. Always runs. |
| `MigrationTests` | Frozen-fixture migration: creates a V1 in-memory store, inserts records, migrates through V2→V3→V4→V5, asserts data integrity at each stage. Always runs (in-memory, no network). |
| `StringSanitizerTests` | Injection patterns stripped; apostrophes preserved; truncation; newline collapse. Always runs. |
| `TimerParseServiceTests` | Regex tier and verb-gate logic across cooking-verb / non-verb step text. Always runs. |
| `TimerServiceTests` | State machine (start/pause/resume/extend/reset), `onFinish` fires once, `format` output. Always runs. |
| `RecipeParsingTests` | `RecipeDTO` JSON decode, partial-JSON fallbacks, malformed-JSON nil paths, `JSONExtract` prose extraction, doneness verdict mapping, SSE delta extraction. Always runs. |
| `VertexAuthTests` | JWT assembly, token caching, dedup of concurrent callers. Skipped when offline. |
| `HomeViewModelTests` | Analyze success/error paths, offline guard, ingredient persistence. Skipped when offline. |
| `CookingViewModelTests` | Step advance/back, session persist/resume, completion flag, voice-command dispatch. Skipped when offline. |
| `TasteProfileServiceTests` | Clause gate (< 3 rated cooks → nil), affinity weighting, word-count cap. Always runs. |
| `PantryServiceTests` | Clause assembly, expiry sorting, depletion filtering. Always runs. |
| `ShoppingStoreTests` | Dedup, pantry diff, Reminders export intent. Always runs. |
| `DinnerPlanStoreTests` | 7-day window, pruning, planning-clause emission. Always runs. |

---

## Repository layout

```
CokkeryDev/
├── coockery app/
│   ├── App/
│   │   ├── AppEnvironment.swift        DI container, SwiftData stack, 3-tier recovery, bundle seed
│   │   └── AIClient.swift              AIClientProtocol definition
│   ├── Schema/
│   │   ├── CokkeryMigrationPlan.swift  V1→V2→V3→V4→V5 lightweight migration plan
│   │   ├── CokkerySchemaV1.swift       Frozen nested @Model copies (original)
│   │   ├── CokkerySchemaV2.swift       Frozen (drops Ingredient, ChatMessage, heroImageURL)
│   │   ├── CokkerySchemaV4.swift       Frozen (adds PantryItem)
│   │   └── CokkerySchemaV5.swift       Active (refs live @Model classes; adds chatTranscriptData)
│   ├── Models/
│   │   ├── Recipe.swift                SwiftData @Model + CookingStep child
│   │   ├── CookingSession.swift        @Model: rating, notes, chatTranscriptData
│   │   ├── PantryItem.swift            @Model: shelf-life, depletion, restock flag
│   │   ├── RecipeDisplay.swift         Non-persisted @Observable wrapper for chat/suggest UI
│   │   ├── RecipeChatMessage.swift     Non-persisted chat message with streaming state
│   │   └── StoredChatMessage.swift     Codable DTO for chatTranscriptData blob
│   ├── Services/
│   │   ├── GeminiClient.swift          AIClientProtocol impl; two models via Vertex AI
│   │   ├── VertexAuth.swift            OAuth 2.0 / JWT token service (RS256, cached TTL)
│   │   ├── PromptBuilder.swift         Pure static prompt-fragment assembly
│   │   ├── PromptContext.swift         Typed context bag injected into suggest calls
│   │   ├── StringSanitizer.swift       Prompt-injection guard; preserves apostrophes
│   │   ├── EpicurePairingService.swift 2.2 MB on-device embedding engine (Accelerate)
│   │   ├── EpicureGrounding.swift      Converts pairings into prose grounding clauses
│   │   ├── TasteProfileService.swift   On-device taste affinity from rated cook history
│   │   ├── PantryService.swift         Pantry clause builder; depletion matching
│   │   ├── ShoppingStore.swift         @Observable shopping list (UserDefaults JSON)
│   │   ├── DinnerPlanStore.swift       @Observable 7-day dinner plan (UserDefaults JSON)
│   │   ├── CalendarService.swift       EventKit dinner-event write (protocol-seamed for tests)
│   │   ├── TimerService.swift          Date-anchored timer with Live Activity + notifications
│   │   ├── TimerParseService.swift     Two-tier duration extraction (regex + FoundationModels)
│   │   ├── VoiceControlService.swift   SFSpeechRecognizer on-device voice commands
│   │   ├── OnDeviceTextService.swift   FoundationModels ingredient categorisation + glance labels
│   │   ├── UsageMeter.swift            Token + cost tracking for Vertex quota awareness
│   │   ├── KeychainService.swift       Vertex SA JSON and other secrets in Keychain
│   │   └── ConnectivityMonitor.swift   Network.framework online/offline state
│   ├── Views/
│   │   ├── Home/                       HomeView, IngredientVerificationView, DinnerPlanningView
│   │   ├── Camera/                     IngredientCaptureView (AVFoundation + PhotosPicker)
│   │   ├── Chat/                       RecipeChatView, RecipePreviewView
│   │   ├── Recipes/                    RecipeCard, MatchPill
│   │   ├── Cooking/                    CookingModeView, TimerRing, StepCard, ChatDrawer, DonenessCheckView
│   │   ├── Completion/                 CompletionView (confetti, rating, share)
│   │   ├── Pantry/                     PantryView, PantryAddItemSheet, ShoppingListView
│   │   ├── Saved/                      SavedRecipesView
│   │   ├── History/                    HistoryView, session detail sheet
│   │   ├── Profile/                    ProfileView (credentials, usage meter, equipment, timer sound, reminders)
│   │   ├── Onboarding/                 OnboardingView (equipment selection)
│   │   └── Shared/                     Design-system components, RootTabView
│   ├── DesignSystem/                   Color, Font, Spacing, Radius, Shadow, Motion tokens
│   └── Resources/
│       ├── Fonts/                      Fraunces72pt (Regular/SemiBold/Bold), Inter (Regular/Medium/SemiBold/Bold)
│       ├── epicure.bin                 2.2 MB on-device embedding file
│       └── epicure_index.json          Ingredient names + axis metadata
├── coockery appTests/
│   ├── TestSupport.swift               quickNetworkAvailable(), makeRealEnv(), TestFixtures
│   ├── TestFixtures/                   vegetables.jpg, pasta.jpg, eggs_and_veggies.jpg
│   └── *Tests.swift                    (see test coverage table above)
├── Cookry/                             WidgetKit + Live Activity extension (bundle: Atlas.coockery-app.Cookry)
├── docs/renovation/                    Audit, roadmap, architecture, and feature-spec documents
├── wire_cokkery.rb                     xcodeproj-gem helper for wiring source + test-target files
├── wire_epicure.rb                     Reference pattern for gem-based pbxproj wiring
└── project.yml                         XcodeGen source of truth (xcodeproj gem for mutations)
```

---

## Fonts

Fraunces (display) and Inter (text) are bundled as `.ttf` files under `Resources/Fonts/` and registered in `Info.plist` under `UIAppFonts`. All call sites use `AppFont.display(_:weight:)` / `AppFont.text(_:weight:)` which resolve to `Font.custom("...", size:, relativeTo:)` — Dynamic Type scales the whole app including timer numerals.

PostScript names: `Fraunces72pt-Regular`, `Fraunces72pt-SemiBold`, `Fraunces72pt-Bold`, `Inter-Regular`, `Inter-Medium`, `Inter-SemiBold`, `Inter-Bold`.

---

## Brand

Cokkery is a warm sous-chef, not a chatty influencer. Terracotta `#D9663F` is the single accent. Fraunces carries the display warmth. No emoji in product UI. Semantic green / amber / red appear only on doneness verdicts and status pills.
