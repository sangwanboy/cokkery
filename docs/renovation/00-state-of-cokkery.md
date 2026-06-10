# State of Cokkery — Codebase Audit Reference

**Document date:** 2026-06-10
**App version:** 1.0 (build 1)
**Project root:** `/Users/tushar/CokkeryDev`
**Bundle ID:** `Atlas.coockery-app`
**Deployment target:** iOS 26.0

This document is the single authoritative reference for the Cokkery codebase as it stands before the 2.0 renovation. Architecture, implementation, and product agents should treat this as ground truth. Where code was read directly it is cited by path and line.

---

## 1. Executive Summary

Cokkery is a personal-device iOS cooking assistant that uses the camera to detect ingredients, then drives a Gemini-on-Vertex AI pipeline to suggest recipes and guide the user step by step through cooking. The app is built entirely in SwiftUI + SwiftData, targets iOS 26, and ships as two targets: the main app (`Atlas.coockery-app`) and a WidgetKit extension (`Atlas.coockery-app.CookryExtension`) for Live Activity support.

The codebase is approximately 38 view files, 4 view models, 18 service files, 10 model/DTO files, and 7 test files. It follows a clear architecture: `@Observable` view models and services, a single `AppEnvironment` injected via SwiftUI environment, SwiftData for persistence, and a protocol-backed AI client (`AIClientProtocol`) making the Gemini integration swappable. Actor discipline is generally good but has two specific violations noted in the debt section.

The app is functionally complete for its v1 scope. Key quality concerns for 2.0 are: no font files are bundled (critical build risk), no SwiftData migration plan exists (crash-loop risk on any schema change), prompt injection surfaces are unguarded, the `CookingSession.chatHistory` schema relationship is entirely dead code, and test coverage is thin — only 6 of 18 services and 1 of 4 view models have unit tests.

---

## 2. Feature Inventory

### 2.1 App Entry and Navigation

**`coockery_appApp.swift`** — App entry. Cold launch shows `SplashView` (~1.8 s). After splash, checks `EquipmentPreferences.shared.hasOnboarded`: if false, presents `OnboardingView`; if true, presents `RootTabView`. Registers custom fonts by PostScript name (Fraunces, Inter) and runs `LiveActivityService.dismissOrphanActivities()` on each launch.

**`RootTabView`** (`Views/Shared/RootTabView.swift`) — iOS 26 `TabView` with native Liquid Glass morphing tab bar. Four tabs: Home (house icon), Saved (heart), History (clock), Profile (person).

### 2.2 Onboarding

**`OnboardingView`** (`Views/Onboarding/OnboardingView.swift`) — First-launch equipment selection. Displays a 2-column grid of `EquipmentTile` components (9 appliance types). `EquipmentPreferences` defaults `gasStove + oven` silently before the view loads; the grid renders all tiles visually unselected even though two are pre-enabled in code (`EquipmentPreferences.swift:75`). The "Get started" CTA is enabled whenever `prefs.enabled` is non-empty, so on a fresh install it is immediately tappable. Sets `hasOnboarded = true` on tap, triggering the swap to `RootTabView`.

### 2.3 Home / Discovery

**`HomeView`** (`Views/Home/HomeView.swift`) — Primary discovery hub. Displays: settings button (gear icon → ProfileView sheet), large "Cook" title, optional resume-cooking card (when an incomplete `CookingSession` exists), large camera CTA, "Chat with the chef" button, and a recent-recipe carousel. Manages `HomeViewModel` for the analyze/suggest pipeline. Navigation flows:
- Camera button → `IngredientCaptureView` sheet → `IngredientVerificationView` sheet → `RecipeChatView` full-screen cover
- "Chat with the chef" → `RecipeChatView` with `.openEnded` entry
- Recipe card long-press → `RecipePreviewView` full-screen cover
- Preview "Start cooking" → `CookingModeView` full-screen cover

**`HomeBackground`** (`Views/Home/HomeBackground.swift`) — Animated mesh gradient backdrop. 3×3 `MeshGradient` with terracotta accents, 8-second animation loop. Purely decorative.

**`IngredientCaptureView`** (`Views/Camera/IngredientCaptureView.swift`) — Full-screen camera sheet. Live `CameraPreview` (AVFoundation), corner bracket overlay, flash toggle, dish text-search field, photo picker, shutter button, and a review panel on capture. Reused by `DonenessCheckView` for the mid-cook photo check. Has a split-brain camera-denied UI (overlay + bottom fallback rendered simultaneously) and a silent empty catch block for capture errors.

**`IngredientVerificationView`** (`Views/Home/IngredientVerificationView.swift`) — Post-analyze verification modal. Shows detected ingredients as removable chips (delete-only, no inline edit), plus an add-ingredient text field. "Find recipes" CTA is disabled until at least one ingredient. `OnDeviceTextService.categorize()` exists and is tested but is never called here; the chip list is always a flat unsorted flow.

### 2.4 Chat-Based Recipe Discovery

**`RecipeChatView`** (`Views/Chat/RecipeChatView.swift`) — Full-screen conversational recipe discovery. Three entry modes: `.dish(String)`, `.ingredients([IngredientDTO])`, `.openEnded`. Scrollable message stack with `ChatBubble` (text + optional image), interleaved `RecipeCard` items, and a bottom input bar. Inline `ConnectivityMonitor` offline banner. Recipe cards tap to open `RecipePreviewView` via a nested `fullScreenCover`. Forces `preferredColorScheme(.light)`, diverging from the app-level adaptive scheme. The `isFavorite` parameter on every `RecipeCard` in the messages list is hardcoded `false` — the `@Query allRecipes` is available but not consulted for this purpose. The `onToggleFavorite` callback on each `RecipeCard` inside messages is an empty closure `{}`.

**`RecipeSuggestionsView`** (`Views/Recipes/RecipeSuggestionsView.swift`) — **Legacy fallback, not in active use.** Marked `// TODO: remove after the chat-based recipe-discovery flow stabilizes` on line 1. Still ships in the bundle. Contains a `FlowLayout` struct that duplicates the one in `IngredientVerificationView`.

### 2.5 Recipe Preview

**`RecipePreviewView`** (`Views/Recipes/RecipePreviewView.swift`) — Full-screen recipe detail. Hero image (or gradient fallback), summary, trust pills ("Made for your kitchen", "Doneness check"), ingredients list, scrollable steps, and a provenance safety footer. The footer ("AI-suggested and tuned to your kitchen. Trust your senses on doneness and food safety.") renders below all steps — below the scroll fold for long recipes — while the "Start cooking" button is pinned at the bottom and always visible. Most users will tap "Start cooking" before reading the safety copy.

### 2.6 Cooking Mode

**`CookingModeView`** (`Views/Cooking/CookingModeView.swift`) — Full-screen cooking guide. Top bar shows recipe name + "Step N of M". Body: `StepCard` (animated with `.asymmetric` transition), optional `TimerRing` for timed steps, action row ("Done with this step" primary button, optional "Check with photo" / "Skip check" ghost buttons). `ChatDrawer` at bottom. Persists/resumes `CookingSession` via `persistOrResumeSession()`. Sets `UIApplication.shared.isIdleTimerDisabled = true` in `.onAppear` / `.onDisappear` — a force-quit leaves the idle timer disabled until next launch. Navigation is forward-only; there is no back-to-previous-step affordance.

Key behavior in `persistOrResumeSession()` (lines 100–110): when entering a new recipe, all other incomplete sessions are immediately marked `isComplete = true` with `endedAt = .now`. Abandoned recipes show as "Done" in History, indistinguishable from completed ones.

**`ChatDrawer`** (`Views/Cooking/ChatDrawer.swift`) — Collapsible bottom drawer wrapping `ChatViewModel`. Drag-to-resize (min 168pt, max 700pt). Static quick-chips: `["Substitute?", "Why this step?", "Help!"]`. No contextual chip generation.

**`DonenessCheckView`** (`Views/Cooking/DonenessCheckView.swift`) — Full-screen photo doneness check. Reuses `IngredientCaptureView` (which still renders the dish text-search field, contextually wrong here — submitting it calls a no-op closure). Async `analyze()` Task has no cancellation token; tapping "Skip check" during analysis dismisses the view but does not cancel the in-flight Gemini call.

**`TimerRing`** (`Views/Cooking/TimerRing.swift`) — Circular progress ring, color-coded by state (running/paused/finished). Rendered by `CookingModeView` when `currentStep.timerSeconds > 0`.

### 2.7 Completion

**`CompletionView`** (`Views/Completion/CompletionView.swift`) — Post-cooking celebration. Radial glow, `ConfettiView` (60fps `TimelineView`), "You made [recipe name]" header, circular hero image (or `PlateHero` fallback + shimmer). "Add to favorites" primary button. "Share dish" ghost button is rendered and tappable but does nothing (line 165: `// Share placeholder — could add UIActivityViewController`). Hero generation uses a 1.2-second `Task.sleep` to wait for a RecipeImageService back-write before triggering a fresh Gemini call; this is a polling-by-sleep anti-pattern that can double Vertex quota usage on slow connections.

### 2.8 Saved / History Tabs

**`SavedRecipesView`** (`Views/Saved/SavedRecipesView.swift`) — Favorites tab. Scrollable `CompactRecipeRow` list filtered by `isSaved == true`. De-favorite button removes the item immediately with no undo. Calls `HeroImageBackfillService` on appear and on count change.

**`HistoryView`** (`Views/History/HistoryView.swift`) — History tab. Lists all `CookingSession` records sorted newest-first with "Done" (green) or "Paused" (amber) status pills. When a session's recipe has been deleted, taps show an alert ("Recipe unavailable") with no navigation to a resolution. Also calls `HeroImageBackfillService` on appear and count change — the single global `RecipeImageService` throttle means a 10-item backfill on one tab stalls the other tab by up to ~11 seconds.

### 2.9 Profile / Settings

**`ProfileView`** (`Views/Profile/ProfileView.swift`) — Accessible as the Profile tab and as a sheet from `HomeView`'s gear icon. When presented as a sheet, `HomeView` injects a "Done" overlay button externally; when accessed as a tab, there is no close button. Cards: Vertex AI service account (JSON paste + Keychain storage), AI usage meter (token counts + cost estimate), kitchen equipment selector, timer sound picker, dinner reminder toggle (5pm local notification).

---

## 3. Architecture Map

### 3.1 Dependency Flow

```
coockery_appApp
  └── AppEnvironment (@Observable, injected via .environment)
        ├── apiClient: AIClientProtocol  ← GeminiClient (live) / MockAIClient (excluded from build)
        ├── keychain: KeychainService
        └── modelContainer: ModelContainer (static lazy)

Views observe AppEnvironment + own @State ViewModels
ViewModels call env.apiClient (async/throws) and env.keychain
Services are singletons (@MainActor @Observable or static)
```

### 3.2 Service Singletons

| Service | Type | Actor | Depends On |
|---|---|---|---|
| `VertexAuth` | `@MainActor @Observable` singleton | MainActor | `KeychainService` |
| `GeminiClient` | factory (no singleton) | none (init on MainActor via `assumeIsolated`) | `VertexAuth`, `URLSession`, `EpicureGrounding` |
| `EpicurePairingService` | optional singleton | none | Bundled `epicure.bin` + `epicure_index.json` |
| `EpicureGrounding` | static singleton (no state) | none | `EpicurePairingService` |
| `EquipmentPreferences` | `@MainActor @Observable` singleton | MainActor | `UserDefaults` |
| `RecipeImageService` | `@MainActor` singleton | MainActor | `AIClientProtocol`, `ModelContext` |
| `HeroImageBackfillService` | `@MainActor` singleton | MainActor | `RecipeImageService` |
| `TimerService` | `@MainActor @Observable` singleton | MainActor | `NotificationService`, `TimerSoundService`, `LiveActivityService` |
| `LiveActivityService` | `@MainActor` singleton | MainActor | `ActivityKit` |
| `NotificationService` | static singleton | none | `UserNotifications` |
| `TimerSoundService` | `@MainActor` singleton | MainActor | `AudioToolbox`, `UserDefaults` |
| `UsageMeter` | `@MainActor @Observable` singleton | MainActor | `UserDefaults` |
| `ConnectivityMonitor` | `@MainActor @Observable` singleton | MainActor | `Network.framework` |
| `KeychainService` | static singleton | none | `Security.framework` |
| `OnDeviceTextService` | static singleton | none | `Foundation.FoundationModels` (guarded) |

### 3.3 View Model Inventory

| ViewModel | Owns | Key State |
|---|---|---|
| `HomeViewModel` | `HomeView` | `isAnalyzing`, `error`, `detectedIngredients`, `suggestedRecipes` — in-memory only, lost on background kill |
| `RecipeChatViewModel` | `RecipeChatView` | `messages`, `isReplying`, `isGeneratingImages`, `lastUserText/Image` |
| `CookingViewModel` | `CookingModeView` | `currentStepIndex`, `isComplete`, `showDonenessCheck`, `showCompletion`, `glanceLabels`, owns `TimerService` + `ChatViewModel` |
| `ChatViewModel` | `ChatDrawer` (inside cooking) | `messages`, `isStreaming`, `error` |

### 3.4 AI Request Pipeline

1. User triggers analyze (camera) or dish-text entry.
2. `HomeViewModel.analyze(imageData:)` → `env.apiClient.analyzeIngredients` → `GeminiClient` → `VertexAuth.accessToken()` → Vertex AI `gemini-3.1-flash-lite`.
3. Detected ingredients shown in `IngredientVerificationView` for edit.
4. User taps "Find recipes" → `RecipeChatView` opens with `.ingredients` entry.
5. `RecipeChatViewModel.requestInitialReply` → `env.apiClient.suggestRecipes` → `GeminiClient` → Vertex AI `gemini-3.1-flash-image-preview` (recipe JSON, temperature 0.4).
6. Each recipe card enqueued to `RecipeImageService` → `env.apiClient.generateDishImage` → Vertex AI `gemini-3.1-flash-image-preview` (image, ~1 RPS throttled).
7. Subsequent chat turns → `env.apiClient.recipeChat` → Vertex AI (same model, history windowed to 8 turns).
8. Cooking guidance → `env.apiClient.chatStream` → `GeminiClient` → `gemini-3.1-flash-lite` (SSE streaming).
9. Doneness checks → `env.apiClient.checkDoneness` → `gemini-3.1-flash-lite`.

**EpicureGrounding** enriches prompts for steps 5, 7 (ingredient/dish path): cosine similarity over 2.2 MB on-device embedding file, generating a flavor-pairing prose clause injected into the system prompt.

---

## 4. Data Layer Detail

### 4.1 SwiftData Schema (v1, no migration plan)

Configured in `AppEnvironment.modelContainer` (`App/AppEnvironment.swift:58`). `fatalError` on initialization failure — any schema mismatch (e.g., after adding a field without a migration plan) produces a crash loop.

**`Recipe`** (`Models/Recipe.swift:9`)
- `id: UUID`, `name: String`, `summary: String`, `totalMinutes: Int`
- `difficultyRaw: String` (backing `RecipeDifficulty` enum; enum stored as raw string)
- `heroImageURL: URL?` (legacy, not populated by current code)
- `heroImageData: Data?` (`@Attribute(.externalStorage)`)
- `matchedIngredients: [String]`, `missingIngredients: [String]` (flat arrays, no per-item confidence)
- `steps: [CookingStep]` (`@Relationship(deleteRule: .cascade)`)
- `isSaved: Bool`, `createdAt: Date`

**`CookingStep`** (`Models/CookingStep.swift:4`)
- `id: UUID`, `order: Int`, `instruction: String`, `label: String?`
- `timerSeconds: Int`, `requiresPhotoCheck: Bool`, `donenessIndicators: String?` (unstructured optional string)
- Owned by `Recipe` via cascade.

**`ChatMessage`** (`Models/ChatMessage.swift:8`)
- `id: UUID`, `roleRaw: String`, `content: String`, `timestamp: Date`, `attachedImageData: Data?`
- Owned by `CookingSession` via cascade. **Never populated in practice** (see §4.3).

**`CookingSession`** (`Models/CookingSession.swift:4`)
- `id: UUID`, `recipeID: UUID` (denormalized — no `@Relationship` to `Recipe`), `recipeName: String`
- `startedAt: Date`, `endedAt: Date?`, `currentStepIndex: Int`, `isComplete: Bool`
- `chatHistory: [ChatMessage]` (`@Relationship(deleteRule: .cascade)`) — **dead relationship**, never populated

**`Ingredient`** (`Models/Ingredient.swift:4`)
- `id: UUID`, `name: String`, `confidence: Double`
- Registered in schema (`AppEnvironment.swift:62`) but **never inserted or queried** in production code.

### 4.2 DTO Layer

`RecipeDTO`, `CookingStepDTO`, `IngredientDTO` mirror the `@Model` classes for JSON wire format. `RecipeDTO.summary` maps to the JSON key `description` (`Recipe.swift:75`). DTOs use lenient `Decodable` (most fields have `try?` fallbacks). `RecipeDTO` lacks `heroImageData` intentionally — images are populated post-decode by `RecipeImageService`. Conversions: `Recipe.init(dto:)` and `RecipeDTO.init(from model:)` are both defined and symmetric except for `heroImageData`, `isSaved`, and `createdAt` (set post-init).

Two non-persisted `@Observable` reference types exist for view-layer state:
- `RecipeDisplay` (`Models/RecipeDisplay.swift`) — wraps `RecipeDTO` + async `imageData`/`imageFailed`
- `RecipeChatMessage` (`Models/RecipeChatMessage.swift`) — chat message with streaming state, `[RecipeDisplay]` array, `isOpener`, `isError`

### 4.3 Data Insertion, Update, and Delete Points

All `context.save()` calls use `try?` — save errors are silently discarded at all seven call sites.

**Insertions:**
- `CookingModeView.persistOrResumeSession`: inserts `Recipe` (if not already stored) and `CookingSession` on cooking start.
- `CompletionView.toggleFavorite` / `generateHeroIfNeeded`: inserts `Recipe` if not yet in store.
- `RecipeChatView`: inserts `Recipe` on favorite toggle if not yet stored.

**Updates:**
- `CookingModeView`: `session.currentStepIndex` on step advance; `session.isComplete + endedAt` on completion; `recipe.heroImageData` backfill.
- `RecipeImageService.run`: writes `heroImageData` to `Recipe` on successful image generation.
- `SavedRecipesView` / `HistoryView` / `RecipePreviewView`: toggle `recipe.isSaved`.

**Deletes:** No explicit `modelContext.delete()` calls anywhere. Cascade rules handle child cleanup when a parent is deleted, but no UI surface currently deletes `Recipe` or `CookingSession` records directly.

### 4.4 Schema Gaps

1. `CookingSession.chatHistory` relationship and `ChatMessage` model exist in schema but are never populated. The cooking chat is in-memory only and lost on dismiss.
2. `Ingredient` model registered in schema, never used.
3. `heroImageURL` on `Recipe` never populated by current code (leftover field).
4. No `VersionedSchema` or `MigrationPlan` — any model-graph change between app versions is a crash loop for existing users.
5. `difficultyRaw: String` instead of a Codable enum stores `RecipeDifficulty` — safe but less rigorous.
6. `CookingSession.recipeID` is a denormalized `UUID` with no `@Relationship` to `Recipe` — resume requires a separate fetch by ID.

---

## 5. Test Coverage Map

### 5.1 Tests Present

| File | Target | What It Tests |
|---|---|---|
| `ChatViewModelTests.swift` | Unit | `ChatViewModel` message ordering, streaming append, empty-message guard, clear, step update. Uses live `AppEnvironment` (hits network without creds or silently fails). |
| `EpicureGroundingTests.swift` | Unit | Golden pairing scores (tomato-basil ≈0.27, tomato-garlic ≈0.45), centroid flavors, plural resolution, grounding text format. Requires bundled `epicure.bin`. |
| `OnDeviceTextServiceTests.swift` | Unit | Graceful fallback contract only: `glanceLabel` and `categorize` return nil when model unavailable; `parseCategories` output validation. |
| `RecipeParsingTests.swift` | Unit | `RecipeDTO`/`RecipeListPayload` JSON decode, partial-JSON fallbacks, malformed-JSON nil paths, `JSONExtract` prose extraction, `DonenessResultDTO` verdict mapping, `GeminiSSE` delta extraction. |
| `TimerServiceTests.swift` | Unit | Timer state machine (start/pause/resume/extend/reset), `onFinish` fires once, `format` output. Async 200ms tick waits. |
| `coockery_appTests.swift` | Unit | `1 + 1 == 2` sanity. No app logic. |
| `coockery_appUITests.swift` | UI | Full cooking flow (mock button path), live Gemini smoke test, full journey (camera → suggestions → cook → doneness → completion → save), tab bar navigation. All snapshot via `XCTAttachment`. |

### 5.2 Untested Surfaces (Production Code)

Services with zero unit tests: `GeminiClient`, `VertexAuth`, `KeychainService`, `UsageMeter`, `NotificationService`, `RecipeImageService`, `HeroImageBackfillService`, `ConnectivityMonitor`, `EquipmentPreferences`, `TimerSoundService`, `LiveActivityService`, `OnDeviceTextService` (model-present paths).

View models with zero unit tests: `HomeViewModel`, `CookingViewModel`, `RecipeChatViewModel`.

### 5.3 Mock Infrastructure State

`MockAIClient` (`Services/MockAIClient.swift`) is **excluded from the app target** via `project.yml:29` (`excludes: ["Services/MockAIClient.swift"]`). It is not referenced by any test file. It is missing the `recipeChat` method required by `AIClientProtocol` (`AIClient.swift:15`). If it were ever added to a test target, it would fail to compile.

`ChatViewModelTests` comment (line 12–13) explicitly notes: "Mock mode was removed app-wide in a prior session — these tests... now have no fixture to drive them." The `sendAppendsStreamedContentToAssistantMessage` test asserts on word content from the MockAIClient's context-aware responses, but it will either fail (no credentials) or pass nondeterministically against live Gemini.

---

## 6. Resources and Build Configuration

### 6.1 Bundle Resources

| Resource | Size | Location |
|---|---|---|
| `AppIcon.appiconset` | 1024×1024 PNG | `coockery app/Assets.xcassets/AppIcon.appiconset/` |
| `LaunchBackground.colorset` | Light + Dark colors | `coockery app/Assets.xcassets/` |
| `epicure.bin` | 2,198,680 bytes (2.2 MB) | `coockery app/Resources/` |
| `epicure_index.json` | 56,033 bytes | `coockery app/Resources/` |
| `MockRecipes.swift` | source | `coockery app/Resources/Mocks/` |

**Fonts: NOT BUNDLED.** `AppFont.swift` references `Fraunces72pt-Regular/SemiBold/Bold` and `Inter-Regular/Medium/SemiBold/Bold` by PostScript name via `Font.custom()`. No `.ttf` or `.otf` files exist anywhere in the project tree. `Info.plist` has no `UIAppFonts` key. The `README.md` and `AGENTS_LOG.md` describe a planned bundling step that was never executed. **This is a critical risk: all display text falls back to system fonts at runtime and at App Store submission.** Resolution requires either downloading and bundling the font files with a `UIAppFonts` registration, or switching all call sites to system fonts.

### 6.2 Info.plist

`CFBundleDisplayName`: "Cookery". `CFBundleShortVersionString`: 1.0. `CFBundleVersion`: 1.
Privacy strings present: `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSLocalNetworkUsageDescription`.
`NSAppTransportSecurity.NSAllowsArbitraryLoads`: `false` (HTTPS enforced).
`ITSAppUsesNonExemptEncryption`: `false`.
`UIBackgroundModes`: `["processing"]`.
No `UIAppFonts` key.

### 6.3 PrivacyInfo.xcprivacy

Present at `coockery app/PrivacyInfo.xcprivacy`. Compliant with App Store May 2024+ requirements. `NSPrivacyTracking: false`. Four required-reason API declarations: `UserDefaults` (CA92.1), `FileTimestamp` (C617.1), `DiskSpace` (E174.1), `SystemBootTime` (35F9.1).

### 6.4 Build Configuration and Signing

**No xcodegen installed** — Homebrew is broken on this machine (macOS 26.5). The `project.yml` is the source of truth but pbxproj is maintained manually via the `xcodeproj` Ruby gem (`wire_epicure.rb` is the reference script for the pattern).

`CODE_SIGN_STYLE: Automatic`. `DEVELOPMENT_TEAM` not set in `project.yml` or `pbxproj` — relies on Xcode automatic signing with the user's Apple ID. No `.entitlements` file present (acceptable for current feature set).

Four targets: `coockery app`, `CookryExtension`, `coockery appTests`, `coockery appUITests`. All iOS 26.0. No drift between `project.yml` and `pbxproj` detected.

`MockAIClient.swift` is listed under `targets.coockery app.sources.excludes` in `project.yml:29`, removing it from the app binary while leaving it in the filesystem.

---

## 7. UX Friction List

The following issues were verified by reading source code. They are listed roughly in user-journey order.

1. **Onboarding silent pre-selection** — `EquipmentPreferences.shared` defaults `gasStove + oven` before `OnboardingView` renders (`EquipmentPreferences.swift:75`). The grid renders all tiles visually unselected. The "Get started" button is immediately enabled. Users who skip the grid cook with equipment the AI assumes they have.

2. **Splash/onboarding double-mount** — Both `OnboardingView` and the splash are mounted simultaneously when `hasOnboarded == false` (`coockery_appApp.swift:29–52`). On slow devices, `EquipmentPreferences.shared` (MainActor) may not have initialized before the splash fades, producing a brief blank frame.

3. **Camera-denied split-brain UI** — `IngredientCaptureView` renders both a full-screen "Camera access denied" overlay with no action button AND a "Choose a photo / Open Settings" bottom fallback when permission is denied (`IngredientCaptureView.swift:44–49, 267–304`). Two separate regions describe the same error.

4. **Silent capture failure** — The `catch` block for hardware capture failures at `IngredientCaptureView.swift:358–366` is empty. The shutter view silently resets with no user-facing error or retry guidance.

5. **No offline guard before analyze** — `HomeView` never checks `ConnectivityMonitor.isOnline` before triggering `HomeViewModel.analyze()`. The loading overlay runs for the full network timeout before showing a raw `URLError.localizedDescription` toast.

6. **Detected ingredients lost on background kill** — `HomeViewModel.detectedIngredients` is in-memory only. A background app kill during the analyze overlay requires the user to restart the full capture flow. The `Ingredient` SwiftData model exists but is never used for this purpose.

7. **No inline edit on ingredient chips** — `IngredientVerificationView` only supports delete + re-add. Correcting a misidentified ingredient requires two interactions.

8. **`OnDeviceTextService.categorize` dead in UI** — The method is implemented, tested for fallback behavior, and available, but `IngredientVerificationView` never calls it. The flat chip layout does not group by category regardless of ingredient count.

9. **RecipeCard `isFavorite` hardcoded false in chat** — Every `RecipeCard` in `RecipeChatView`'s message list has `isFavorite: false` hardcoded (`RecipeChatView.swift:241`). Previously saved recipes show a hollow heart in chat.

10. **`RecipeCard.onToggleFavorite` is a no-op in chat** — The favorite heart on recipe cards inside chat messages is bound to an empty closure (`RecipeChatView.swift:249`). Tapping it does nothing.

11. **`kickOffImageGen` infinite poll loop** — `RecipeChatViewModel.kickOffImageGen` polls via a 300ms `while` loop (`RecipeChatViewModel.swift:149–157`) with no timeout. If `RecipeImageService` silently drops an item (e.g., app backgrounded mid-flight), the loop runs forever, locking the send button (`canSend` blocks on `isGeneratingImages`).

12. **`generatingPhotosHint` race disappears** — The hint is only shown when `!vm.isReplying && vm.isGeneratingImages`. On a follow-up chat turn, `isReplying` becomes true before image gen finishes, hiding the hint and leaving a silently disabled send button with no explanation.

13. **Forced light mode in chat** — `RecipeChatView` forces `preferredColorScheme(.light)` (`RecipeChatView.swift:132`). The camera sheet uses `.dark`, completion uses `nil`. Dark-mode users see jarring mode switches across the main user journey.

14. **`RecipeSuggestionsView` dead code with duplicate `FlowLayout`** — Ships in the bundle, is unreachable, and duplicates a `FlowLayout` implementation also present in `IngredientVerificationView`.

15. **Safety footer below the scroll fold** — `RecipePreviewView`'s provenance footer is below all steps in the scroll view; the "Start cooking" button is pinned visible. The safety copy is read after the decision is made.

16. **Abandoned sessions marked "Done" in History** — `CookingModeView.persistOrResumeSession` marks all other incomplete sessions `isComplete = true` when a new recipe starts (`CookingModeView.swift:100–110`). History shows them as green "Done" pills.

17. **Chat history lost on resume** — `CookingSession.chatHistory` relationship exists in the schema but `ChatViewModel` never reads from or writes to it. In-cooking chat context is lost on every dismiss/resume.

18. **Timer notification missing step label** — `TimerService.scheduleNotification` passes `stepLabel: nil` in the call, so Lock Screen notifications always read "Time's up." regardless of the current step (`TimerService.swift:161–171`). The Live Activity widget above it shows the label correctly.

19. **No back-navigation in cooking mode** — Steps are forward-only. Users cannot review a previous step without closing cooking mode, opening recipe preview, and scrolling manually.

20. **Doneness capture shows irrelevant dish-text field** — `DonenessCheckView` reuses `IngredientCaptureView`, which renders the "Or tell me what to cook" text field during a doneness check. Submitting it calls a no-op closure silently.

21. **In-flight analyze Task not cancelled on skip** — `DonenessCheckView.analyze()` Task has no cancellation token. Tapping "Skip check" dismisses the view but the Gemini call continues. If the modal is quickly re-presented for the next step's check, the previous result races against the new capture state.

22. **`CompletionView` sleep anti-pattern doubles image cost** — `generateHeroIfNeeded()` does `Task.sleep(1200ms)` waiting for a `RecipeImageService` back-write (`CompletionView.swift:122`). On slow connections this triggers a second Gemini image-gen call for the same recipe.

23. **"Share dish" button does nothing** — `GhostButton("Share dish")` renders with a share icon but has an empty action closure (`CompletionView.swift:165–167`).

24. **History "Recipe unavailable" alert is a dead end** — The alert text refers users to "the camera or chat" but provides no navigation there. The user must dismiss, switch tabs, and restart the flow manually.

25. **Cross-tab backfill starvation** — Both `SavedRecipesView` and `HistoryView` call `HeroImageBackfillService` on appear and on count change. The global 1100ms `RecipeImageService` throttle is advanced by each enqueue call even for already-in-flight items. A 10-item Saved backfill stalls History backfill by up to ~11 seconds.

26. **ProfileView dual-entry inconsistency** — Profile as tab has no close button (correct). Profile as a sheet from HomeView gets an injected "Done" overlay button. Same screen, two interaction models.

27. **`ConnectivityMonitor.start()` called from multiple sites** — The started guard is safe, but `HomeView`'s analyze path never uses the connectivity state for an upfront offline check; only chat and cooking drawer paths show the offline banner.

28. **Static cooking chat quick-chips** — `ChatDrawer`'s chips are always `["Substitute?", "Why this step?", "Help!"]` (`ChatDrawer.swift:29`). They are never contextual to the current step's content.

29. **`isIdleTimerDisabled` not restored on force-quit** — `onDisappear` does not fire on a force-quit, leaving the screen-wake lock set permanently until the next launch (`CookingModeView.swift:51–55`).

30. **In-chat camera is a stripped-down picker** — `RecipeChatView`'s camera button opens a bare `UIImagePickerController` (`CameraImagePicker`) with no gallery access, no flash, and no retake review. The `ChatDrawer` camera has the same limitation.

31. **`RecipePreviewView` favorite-button row in `SavedRecipesView` has no undo** — De-favoriting is a single tap that immediately commits `recipe.isSaved = false` and saves. No swipe-to-delete, no undo toast.

32. **`AppEnvironment.modelContainer` calls `fatalError` on failure** — Any schema mismatch crashes the app on every launch with no user-visible error or recovery path (`AppEnvironment.swift:70`).

---

## 8. Ranked Technical Debt

Ordered by risk × effort-to-fix, accounting for the planned 2.0 renovation scope.

### DEBT 1 — Prompt injection via unescaped user input
**Risk: HIGH. Effort to fix: LOW.**
`GeminiClient.suggestRecipesForDish()` interpolates raw `dishName` directly into system prompts (`GeminiClient.swift:104, 125, 135`). No length cap, no quote/newline escaping. Same pattern appears in the `recipeChat` anchor string. The planned pantry/planner features will add more user-controlled strings flowing into prompts, multiplying the surface area.

**Fix:** Add a `sanitizeUserInput(_ s: String, maxLength: Int) -> String` utility that truncates and strips embedded quotes and newlines before any string is interpolated into a prompt.

### DEBT 2 — Credential bundle-seed path has no build-time guard
**Risk: HIGH (latent). Effort to fix: LOW.**
`AppEnvironment.applyBundleSeedIfNeeded` looks for `vertex-service-account.json` in the bundle (`AppEnvironment.swift:36–42`). If a developer accidentally drops this file into the project, it ships in the binary. There is no build phase script to fail the build in this case. Also: `KeychainService.Key.anthropicAPIKey` (`KeychainService.swift:13`) is dead code — Anthropic was replaced by Vertex but the key case was never removed, creating confusion.

**Fix:** Add a Run Script build phase that `exit 1` if `find "$BUILT_PRODUCTS_DIR/$PRODUCT_NAME.app" -name "*service-account*" | grep -q .`. Remove the `anthropicAPIKey` case from `KeychainService.Key`.

### DEBT 3 — `VertexAuth.accessToken()` has a race window and `mintToken` uses injected-session workaround
**Risk: MEDIUM-HIGH. Effort to fix: LOW.**
In `VertexAuth.accessToken()` (`VertexAuth.swift:65–78`), `defer { inFlight = nil }` clears the in-flight task after `return try await task.value` returns. Two concurrent callers hitting the narrow post-completion/pre-nil window could both proceed past the `if let task = inFlight` dedup guard. Additionally, `mintToken()` uses `URLSession.shared` hardcoded at line 122 instead of the injected `session` stored at init — the injected session (for testability) is silently bypassed for token exchange.

**Fix:** Replace the `defer` pattern with explicit `inFlight = nil` before returning the value. Thread through the injected session to `mintToken()`.

### DEBT 4 — Triplicated prompt schema across three GeminiClient methods
**Risk: MEDIUM. Effort to fix: MEDIUM.**
`suggestRecipes`, `suggestRecipesForDish`, and `recipeChat` each contain the full step JSON schema, rules block, and `equipmentClause` assembly logic copied verbatim (`GeminiClient.swift:46–250`). Any schema addition (e.g., a pantry field for 2.0) must be applied in all three locations with no compiler enforcement. The step-schema JSON example is replicated three times; `equipmentClause` construction is at lines 48–50, 99–101, and 152–154.

**Fix:** Extract `private static func stepSchemaJSON() -> String`, `private static func recipeRulesBlock() -> String`, and `private static func equipmentClause() -> String` static helpers. Compose all three methods from these primitives.

### DEBT 5 — `CookingSession.chatHistory` is a dead schema relationship
**Risk: MEDIUM (schema migration). Effort to fix: LOW.**
`CookingSession` declares `@Relationship(deleteRule: .cascade) var chatHistory: [ChatMessage]` (`CookingSession.swift:13`). `ChatMessage` is registered in the `ModelContainer` schema. No code path ever appends a `ChatMessage` to a `CookingSession`. The in-cooking chat messages live only in `ChatViewModel.messages` (in-memory, lost on dismiss). The schema carries the dead relationship and a dead model registration for no runtime benefit.

**Fix:** Either wire `ChatViewModel` to persist messages to `session.chatHistory` on each turn, or drop `chatHistory` from `CookingSession` and remove `ChatMessage.self` from the schema. The 2.0 schema migration is the right moment to clean this up — piggyback it rather than requiring an additional migration later.

### DEBT 6 — Pervasive `try? context.save()` silences all save errors
**Risk: MEDIUM. Effort to fix: LOW.**
All seven `context.save()` call sites use `try?` (`CookingModeView.swift:25, 31, 92, 128`; `HistoryView.swift:133`; `SavedRecipesView.swift:56, 131`; `RecipeImageService.swift:109`). A failed save is silent. The most dangerous cases are the `CookingSession` creation (line 128) and completion marking (line 31) — failure silently corrupts the resume-card state.

**Fix:** Extract `func save(context: ModelContext, file: String = #file, line: Int = #line)` that calls `try context.save()` and in DEBUG mode logs or asserts on failure. Replace all `try? context.save()` call sites.

### DEBT 7 — `MockAIClient` missing `recipeChat` conformance and excluded from build
**Risk: MEDIUM. Effort to fix: LOW.**
`MockAIClient` does not implement `recipeChat(history:context:)` which is required by `AIClientProtocol` (`AIClient.swift:15`). It is currently excluded from the app target (`project.yml:29`) and not added to any test target, so the missing conformance is silently masked. If any test or preview attempts to instantiate `MockAIClient`, it is a hard build failure. `ChatViewModelTests` also notes (line 12–13) that "Mock mode was removed app-wide" — tests that rely on mock streaming are now network-dependent.

**Fix:** Add the missing `recipeChat` stub to `MockAIClient`. Add `MockAIClient.swift` to the test target sources in `project.yml`. Wire `ChatViewModelTests` and new `RecipeChatViewModel` tests to use it.

### DEBT 8 — No SwiftData migration plan; `fatalError` on schema failure
**Risk: HIGH at migration time. Effort to fix: MEDIUM.**
`AppEnvironment.modelContainer` calls `fatalError` if `ModelContainer` initialization fails (`AppEnvironment.swift:70`). There is no `VersionedSchema` or `MigrationPlan`. Any model-graph change between app versions — adding a field, renaming a relationship, dropping a model — is a crash loop for all existing users until a migration is defined. The schema already has vestigial fields (`heroImageURL` on `Recipe`, the dead `chatHistory` relationship on `CookingSession`, and the unused `Ingredient` model) that accumulated without migration handling.

**Fix before any schema change:** Define `enum CokkerySchemaV1: VersionedSchema` with the current models. Define a `CokkeryMigrationPlan` with a `lightweightMigrationStage` from V1 → V2. Replace `fatalError` with a fallback that wipes and recreates in-memory if migration fails (with a user-visible "Data reset" notice as last resort).

### DEBT 9 — `GeminiClient.init` uses `MainActor.assumeIsolated` unsafely
**Risk: MEDIUM. Effort to fix: LOW.**
`GeminiClient.init` calls `MainActor.assumeIsolated { VertexAuth.shared }` to access the MainActor singleton from a non-isolated init context (`GeminiClient.swift:18`). `assumeIsolated` is a runtime assertion, not a compile-time guarantee — calling it from a non-MainActor context crashes with a precondition failure. The current call sites are safe (AppEnvironment.init runs on MainActor), but this is a fragile constraint that will become a runtime crash if `GeminiClient` is ever instantiated from a detached task or background context in 2.0.

**Fix:** Annotate `GeminiClient.init` with `@MainActor`, or require `VertexAuth` as a non-optional parameter so callers provide it from the correct actor context.

### DEBT 10 — Manual pbxproj management with no xcodegen; `Ingredient` model wastefully in schema
**Risk: MEDIUM ongoing, HIGH during 2.0 SPM modularization. Effort to fix: MEDIUM.**
Homebrew is broken on this machine; xcodegen cannot be installed. All Xcode project file changes are made manually via the `xcodeproj` Ruby gem (reference: `wire_epicure.rb`). This creates ongoing fragility: files present on disk but not added to the Xcode group silently exclude from the build. Diff reviews of `project.pbxproj` are opaque due to gem-generated 8-hex UUIDs. Additionally, `Ingredient.self` is registered in the `ModelContainer` schema (`AppEnvironment.swift:62`) but is never inserted, queried, or used anywhere in the app — it wastes a schema slot and must be handled in a future migration.

**Mitigations:** Document the xcodeproj gem workflow in `CLAUDE.md`. Add a CI step that confirms all `.swift` files under the app directory are present in `project.pbxproj`. Remove `Ingredient.self` from the schema in the V1→V2 migration. During 2.0 SPM modularization, formalize the pbxproj wiring process before the module split begins.

---

## 9. Open Questions for the Architecture Phase

The following questions are unresolved and should be addressed before any 2.0 design is finalized.

1. **Schema V2 scope.** Which model changes does 2.0 require — new `Pantry`, `MealPlan`, `ShoppingList` models? This determines what goes into the `VersionedSchema V1 → V2` migration plan and how many new model registration slots are needed. The dead `Ingredient` and `chatHistory` cleanup should be bundled into this migration.

2. **Font bundling.** Will 2.0 continue with Fraunces + Inter, or switch to system fonts? If custom fonts are kept, the `.ttf` files must be sourced (Fraunces from Google Fonts, Inter v4.1 from GitHub), placed under `coockery app/Resources/Fonts/`, added to the `PBXResourcesBuildPhase`, and registered in `Info.plist` under `UIAppFonts`. This is a prerequisite for any App Store submission.

3. **GeminiClient modularization.** Should `GeminiClient` move to an SPM package in 2.0? If so, the `MainActor.assumeIsolated` violation in `init` must be resolved before the move (a package boundary makes actor isolation explicit). Should the three recipe-generation methods be refactored into a shared `PromptBuilder` before or as part of this move?

4. **`CookingSession.chatHistory` fate.** Should in-cooking chat be persisted for 2.0 (resume and also searchable history), or is the current in-memory-only behavior acceptable? If persistence is wanted, `ChatViewModel` needs to write to `session.chatHistory` on each turn and read it on resume. If not, `chatHistory` and `ChatMessage` should be removed from the schema in the V2 migration.

5. **`MockAIClient` restoration.** The 2.0 `RecipeChatViewModel`, `HomeViewModel`, and `CookingViewModel` all need unit tests. This requires a functional mock. Will `MockAIClient` be restored as a proper in-memory stub (added to the test target, `recipeChat` stub added), or will a new protocol-backed `StubAIClient` be created fresh?

6. **Offline UX strategy.** The current app has connectivity awareness only in the chat surfaces. Should 2.0 adopt a consistent offline policy — e.g., a global `ConnectivityMonitor` banner in `RootTabView`, an offline guard before the camera capture flow fires, and a queued-retry mechanism for failed image gen? This affects `HomeView`, `RecipeChatView`, `RecipeImageService`, and `CookingViewModel`.

7. **`RecipeSuggestionsView` removal timing.** The legacy one-shot view is marked for removal. Before any 2.0 code touches the view layer, it should be deleted and the duplicate `FlowLayout` consolidated. Is there any regression risk, or is the chat flow confirmed stable enough to remove it immediately?

8. **Image generation quota strategy.** The current 1100ms global throttle was set empirically. For 2.0 with pantry and planner features potentially generating images for many more recipes, is the single global `RecipeImageService` throttle the right architecture, or should image gen move to a background operation queue with explicit priority tiers (cooking-active > suggestions > backfill)?

9. **`CompletionView` share feature.** The "Share dish" button (`CompletionView.swift:165`) is a rendered, tappable no-op. Should it be implemented (via `UIActivityViewController`) or removed for 2.0? If implemented, it needs access to the hero image `Data` and the recipe name.

10. **Entitlements and capabilities.** The 2.0 feature set (pantry, meal planner, shopping) may introduce iCloud sync, background fetch, or Siri integration. Each capability requires a corresponding `.entitlements` file entry. Will any of these be part of the initial 2.0 scope?
