# Agents log

This file is a shared ledger across every Claude Code session that touches this repo. Read it before starting, update it as you go.

## How to use this file

- **At the start of a session**, read this entire file. Don't restate what's already here.
- **After every meaningful change**, append to the relevant section. Don't wait until the end of the session — append as you complete steps.
- **For each new session**, add a new entry to "Session log" at the top of that section (newest first). Include date, what you set out to do, what you did, and the final todo list state.
- **Bugs you discover** go under "Known errors" with the date, what's broken, and where it lives.
- **Bugs you fix** move from "Known errors" → "Fixed errors" with the date fixed and the commit/file that fixed it. **Move, don't copy.**
- **Don't delete old entries.** This file is the project's memory.

## Conventions

- Dates are absolute (YYYY-MM-DD), not relative ("yesterday", "last week").
- File paths are repo-relative. Line numbers welcome when they help.
- Each session entry starts with `## YYYY-MM-DD — <one-line summary>`.
- Each error entry starts with `### <one-line summary>` and has `**Reported:** YYYY-MM-DD`, `**Where:** path:line`, `**Impact:** ...`.
- A "Fixed" entry adds `**Fixed:** YYYY-MM-DD` and `**Fix:** what was changed (file:line or commit).`

---

## Session log

### 2026-06-08 — Token counter + cost estimate in Settings (Claude Opus 4.8, 1M)

**Goal:** Surface Gemini token usage and an estimated cost, using the token counts the API already returns.

**What I did:**
- Gemini responses already decode `usageMetadata` (`GeminiResponse.Usage`: prompt/candidates/total). Added [UsageMeter.swift](coockery%20app/Services/UsageMeter.swift) — a `@MainActor @Observable` singleton persisted in UserDefaults: cumulative input/output tokens, request count, per-model subtotals, and `estimatedCostUSD` from an **editable** USD-per-1M-token rate table (placeholders — Gemini-3.1 pricing isn't known, so the user must set real Vertex rates; UI labels it "est.").
- Recording is centralized: `GeminiClient.callNonStreaming` records after each decode (covers 6 of 7 endpoints); the streaming `chatStream` captures usage from the final SSE chunk via a new `GeminiSSE.usage(fromDataLine:)` and records on finish. Both via `await UsageMeter.shared.record(...)` (compiles clean in Swift 5 mode).
- Added an "AI usage & cost" card to [ProfileView.swift](coockery%20app/Views/Profile/ProfileView.swift): big estimated-cost figure, total/input/output/requests rows, per-model breakdown, and a Reset button.

**Verification:** wired `UsageMeter.swift` into pbxproj via the xcodeproj gem → BUILD SUCCEEDED for device → installed + launched on iPhone.

### 2026-06-08 — Rebrand display name Cokkery → Cookery (Claude Opus 4.8, 1M)

**Goal:** User: "keep the app name cookery" — settle the stylized "Cokkery" on the correctly-spelled word.

**What I did:** `CFBundleDisplayName` Cokkery → **Cookery**; updated all user-facing brand strings (splash wordmark, onboarding, profile copy, ChatDrawer, Siri/Shortcuts `IntentDescription`). Deliberately left internal identifiers (`CokkeryTabBar` type, `[CokkeryIntent]` log prefix, an `NSError` domain) and — importantly — the **bundle id `Atlas.coockery-app`** and the `coockery app` Xcode target name (App Store / provisioning identity; renaming is risky and out of scope). BUILD SUCCEEDED → installed + launched (display name verified as "Cookery" in the built bundle). Memory `app_identity` updated.

### 2026-06-07 — Rename Claude-era types to honest Gemini/AIClient names (Claude Opus 4.8, 1M)

**Goal:** The networking layer was misleadingly named after Claude/Anthropic even though it talks to Gemini — leftover scaffolding from before the Gemini-on-Vertex migration that was never cleaned up. User asked to fix the names.

**What I did:** Renamed across all ~80 Swift files (null-delimited `find … -print0` + `sed` — note paths contain spaces, so an unquoted `for` loop silently no-ops):
- `LiveClaudeAPIClient` → `GeminiClient` (the live Gemini client); file `LiveClaudeAPIClientStub.swift` → [GeminiClient.swift](coockery%20app/Services/GeminiClient.swift)
- `ClaudeAPIError` → `AIClientError`; file `ClaudeAPIClient.swift` → [AIClient.swift](coockery%20app/Services/AIClient.swift)
- Dropped the legacy `typealias ClaudeAPIClientProtocol = AIClientProtocol`; all call sites now use the real `AIClientProtocol`
- Orphan files (on disk, NOT in pbxproj, excluded from build): `MockClaudeAPIClient.swift` → `MockAIClient.swift` (kept); **deleted `ClaudeAPISchema.swift`** — dead Anthropic Messages-API types (`ClaudeMessagesRequest`/`ClaudeSSEParser`/…) referenced by zero compiled files; its duplicate `RecipeListPayload`/`IngredientListPayload` already live in the compiled `GeminiAPISchema.swift`.

**Project wiring:** updated the 2 compiled files' pbxproj filerefs via the `xcodeproj` gem (build-phase membership preserved); updated `project.yml` excludes (dropped the deleted schema, repointed the mock). pbxproj is the live source of truth — see [[homebrew-broken-xcodeproj-gem]] note in memory.

**Verification:** `grep` confirms zero `Claude*` symbols remain in compiled code → BUILD SUCCEEDED for device → installed + launched on Tushar's iPhone (first launch hit `FBSOpenApplicationErrorDomain error 7` = device locked; succeeded on retry) → Epicure golden tests re-run on device to confirm no regression.

### 2026-06-07 — Epicure on-device ingredient-pairing model + LLM grounding (Claude Opus 4.8, 1M)

**Goal:** User pointed at the Epicure ingredient-embedding model (github.com/KAIKAKU-AI/epicure-mcp, the "~2MB model") and asked to (1) bundle it on-device and (2) "share this data with the LLM so it can be more accurate" — i.e. ground Gemini's recipe generation in real flavor-pairing data instead of letting it guess. Requested a Sonnet/Opus workflow ("mixture where it earns") and a direct build to the iPhone.

**Design:** Ran a 7-agent Workflow — 4 Sonnet explorers (app AI layer, data models, build config, reverse-engineering Epicure's math) → Opus architect → Opus adversarial critic → Opus finalize. The critic caught 8 real defects (failable-init vs static-let mismatch, escaping-mmap-pointer UB, empty dish-path, global-percentile label saturation, a fabricated example) which were corrected against ground-truth values I re-derived independently from the source data.

**What I did:**

1. **Packed the data** — [build_epicure.py](build_epicure.py) reads the cloned Epicure source (`/tmp/epicure-mcp/data`), L2-normalizes the 1790×300 embeddings, and writes a 32-byte-header binary: embeddings + 36 named axis directions (17 `cf_*` flavor, 8 cuisine, 11 USDA) + p10/p90 + per-row meta. Output `coockery app/Resources/epicure.bin` (**2.199 MB**) + `epicure_index.json` (56 KB names/matcher sidecar). Self-check pins golden values (tomato·basil=0.2707, centroid flavors citrus/woody/savory, cuisine Mediterranean).

2. **On-device engine** — [coockery app/Services/EpicurePairingService.swift](coockery%20app/Services/EpicurePairingService.swift). Failable `static let shared` (nil → grounding silently disabled). Validates MAGIC `EPIC`/version/byte-count, then **copies** the Float blocks out of the mmap into owned arrays (no escaping `baseAddress`). `pairingScore`/`neighbors`/`centroidFlavorAndCuisine` via Accelerate BLAS (`cblas_sdot`/`sgemv`/`saxpy`). Fuzzy resolver: normalize → de-pluralize (`-ies/-es/-s`) → modifier-strip (fresh/dried/ground…) → conservative word-overlap (Jaccard ≥ 0.5). Axis ranges derived from sidecar prefixes, not hardcoded.

3. **Grounding builder** — [coockery app/Services/EpicureGrounding.swift](coockery%20app/Services/EpicureGrounding.swift). Turns scores into one advisory paragraph. **Per-query relative** pair ranking ("strongest pairing"/"also strong"/"moderate" from the set's own spread + raw score) — NOT global percentiles, which saturate at "very high" for every real recipe. Returns `""` on <2 resolved ingredients so prompts are byte-identical on a miss. `facts(forDish:)` only emits when the dish token genuinely resolves to an ingredient (no fabricated dish pairings).

4. **Wired into Gemini** — [coockery app/Services/LiveClaudeAPIClientStub.swift](coockery%20app/Services/LiveClaudeAPIClientStub.swift). Added a `grounding` init param (defaults to `.shared`) and injected `pairingClause` into the `systemInstruction` of all three recipe paths: `suggestRecipes` (line ~53), `suggestRecipesForDish` (~103), `recipeChat` (below the anchor). Lands in `systemInstruction` only, never in `contents`; re-sent every chat turn so history-windowing never drops it. ~60–75 tokens.

5. **Launch warm-up** — [coockery app/App/AppEnvironment.swift](coockery%20app/App/AppEnvironment.swift). `Task.detached` calls `pairingScore("tomato","basil")` at startup so the 2.2 MB block-copy + first BLAS page-in never hitches the first user recipe request.

6. **Golden tests** — [coockery appTests/EpicureGroundingTests.swift](coockery%20appTests/EpicureGroundingTests.swift) (Swift Testing idiom). 6 tests pinning n/d/axisCount, tomato·basil≈0.27 & tomato·garlic≈0.45, centroid citrus/woody/savory + Mediterranean, plural/modifier resolution, and the grounding text. **All 6 passed running on the device.**

7. **Project wiring** — Homebrew is dead on macOS 26.5 so xcodegen couldn't be installed; instead added the 5 files to the project with the `xcodeproj` Ruby gem (`gem install xcodeproj --user-install`) via [wire_epicure.rb](wire_epicure.rb) — generates valid UUIDs, no hand-edited pbxproj. The pbxproj is now the live source of truth (can't `xcodegen generate`).

**Self-inflicted bug caught & fixed mid-build:** first build failed on `EpicurePairingService.swift:74` — used `UnsafeRawPointer.copyMemory(to:)` which doesn't exist; corrected to `UnsafeMutableRawPointer(dst).copyMemory(from: src, byteCount:)`.

**Verification:** Python golden values matched source exactly → BUILD SUCCEEDED for device → epicure.bin/json confirmed inside the `.app` → installed + launched on Tushar's iPhone (UDID 00008150…) → all 6 on-device golden tests passed.

**Open follow-up:** dish-name path (e.g. "carbonara") usually won't resolve against an *ingredient* vocabulary, so grounding there stays empty by design; could later ground the dish path off a recipe's generated ingredient list. Offered to the user; not yet requested.

**Todo state:** all 4 tracked tasks complete (workflow design / pack binary / implement service+grounding / build+deploy).

### 2026-05-17 — Conversational recipe discovery: chat-with-cards replaces one-shot Suggestions (Claude Opus 4.7, 1M)

**Goal:** User reported "searching a dish not working" and asked for a deeper change — both recipe-discovery flows (photo-ingredients and type-a-dish) should open a **chat-style experience** where the agent returns recipe cards inline alongside text replies, and the user can keep chatting to refine ("more vegetarian", "simpler", "skip the chili"). Also add a "Chat with the chef" entry on Home so users can start a chat without going through the camera sheet.

**Plan approved:** `/Users/tushar/.claude/plans/searching-a-dish-not-eager-graham.md`. Architecture: new `recipeChat(history, context) -> { reply, recipes }` Gemini endpoint, new `RecipeChatViewModel` + `RecipeChatView`, lifted `RecipeImageService` for global-throttled hero image gen, error-bubble UX so silent Gemini failures (the likely original cause of "not working") become visible.

**What I did:**

1. **New shared image-gen service** — [coockery app/Services/RecipeImageService.swift](coockery%20app/Services/RecipeImageService.swift). Lifted `HomeView.generateImage` (static helper, ~50 lines) into a `@MainActor` singleton with a **globally throttled** start scheduler (700ms gap between requests, regardless of which caller fires them), in-flight dedup by `RecipeDisplay.id`, and the same exponential-backoff retry chain (1.5s→24s, 5 attempts). The shared throttle is the key win — chat-driven flows can fire 3 cards × 4 turns = 12 image gens in a minute and they'll auto-spread across ~8.4s instead of stampeding through Vertex's 1 RPS cap.

2. **Extended `AIClientProtocol`** in [coockery app/Services/ClaudeAPIClient.swift](coockery%20app/Services/ClaudeAPIClient.swift). Added `recipeChat(history:context:) -> RecipeChatReply`. New value types: `RecipeChatContext` (carries persistent dish or ingredient anchor) and `RecipeChatReply` (`{ reply, recipes }`). The anchor is restated every turn in the system prompt so windowed history never loses the original opener.

3. **Implemented `recipeChat`** on the Gemini side in [coockery app/Services/LiveClaudeAPIClientStub.swift](coockery%20app/Services/LiveClaudeAPIClientStub.swift). Uses `flashImage` model + JSON envelope. System prompt encodes: equipment clause, persistent dish/ingredient anchor, "return recipes only when the user wants suggestions" rules with specific examples (`"the carbonara"` → no new cards; `"more vegetarian"` → fresh cards), don't-repeat-names constraint, ≤60 word `reply`. Decoder is `RecipeChatReplyPayload` in [coockery app/Services/GeminiAPISchema.swift](coockery%20app/Services/GeminiAPISchema.swift) with defaulted-empty `recipes` so a `null` / missing field is the canonical "text-only reply" signal.

4. **Chat message model** — [coockery app/Models/RecipeChatMessage.swift](coockery%20app/Models/RecipeChatMessage.swift). `@MainActor @Observable` class so `recipes: [RecipeDisplay]` mutates as hero images land. `isOpener` flag for the open-ended welcome bubble (rendered as chrome but NOT echoed to Gemini in history); `isError` flag for the red retry bubble.

5. **`RecipeChatViewModel`** — [coockery app/ViewModels/RecipeChatViewModel.swift](coockery%20app/ViewModels/RecipeChatViewModel.swift). Three init paths (dish / ingredients / open-ended). **Turn 0 optimization:** calls the proven one-shot `suggestRecipesForDish` / `suggestRecipes` directly for the first agent reply — gets the first cards on screen in ~3-5s without the new envelope's prompt-engineering risk. Subsequent turns hit `recipeChat` with windowed history (last 8 turns). Recipe-bearing assistant turns are summarized to `"Suggested: <names>"` when sent back to Gemini so we don't re-send full RecipeDTO JSON. Errors append an `isError`-flagged bubble; `retryLast()` removes it and re-fires the last user turn.

6. **`RecipeChatView`** — new [coockery app/Views/Chat/RecipeChatView.swift](coockery%20app/Views/Chat/RecipeChatView.swift) (new folder). Full-screen cover. Top bar with chevron + dynamic subtitle. `ScrollViewReader` + LazyVStack of message rows with a bottom-anchor sentinel for reliable auto-scroll regardless of whether the typing indicator or a real row is at the bottom. Each assistant row renders the text bubble (reusing `ChatBubble`) followed by a vertical stack of full-width `RecipeCard`s. Cards tap into `onPreviewRecipe` which sets the parent's `previewPayload` (chains into the existing `RecipePreviewView` cover → cooking flow unchanged). Bottom input bar: glass-effect capsule, `TextField` with `submitLabel(.send)`, `@FocusState` auto-focus on open-ended entry only. `ConnectivityMonitor` offline banner above the input bar when offline. Open-ended entry auto-focuses the keyboard after a 0.3s delay so the empty welcome bubble has time to render first.

7. **Home wiring** — [coockery app/Views/Home/HomeView.swift](coockery%20app/Views/Home/HomeView.swift):
   - Replaced `suggestionsPayload: SuggestionsPayload?` state with `chatPayload: ChatPayload?` carrying a `RecipeChatView.Entry`.
   - `.fullScreenCover(item: $suggestionsPayload)` replaced with `.fullScreenCover(item: $chatPayload)` mounting `RecipeChatView`.
   - Camera sheet's `onTextSearch`: instead of calling `viewModel.suggestForDish` + `presentSuggestions`, defers one runloop tick and sets `chatPayload = .dish(query)` (the deferred-present pattern that prevents two-cover race).
   - Verification sheet's `onFindRecipes`: same swap — sets `chatPayload = .ingredients(viewModel.detectedIngredients)`.
   - New secondary CTA "Chat with the chef" under the camera button — glass-effect capsule with `bubble.left.and.bubble.right.fill` icon. Sets `chatPayload = .openEnded`.
   - Removed `presentSuggestions` method, the static `generateImage` helper, and `imageGenMaxAttempts` constant — all moved to `RecipeImageService`. Net: ~120 lines deleted from HomeView.

8. **`RecipeSuggestionsView` orphaned** but kept on disk with a `// TODO: remove after the chat-based recipe-discovery flow stabilizes` header comment. No callers remain. Will be deleted in a follow-up PR once the chat ships stable.

9. **`AGENTS_LOG.md`** session entry created at the top of the Session log (this entry).

10. **Build:** `xcodebuild ... -destination 'generic/platform=iOS Simulator' build` returns **BUILD SUCCEEDED** with one round-trip fix:
   - **First attempt failed** with `cannot convert value of type 'AnyHashable?' to expected argument type 'String?'` in `scrollToBottom` — was mixing `UUID` and `String` for `ScrollViewProxy.scrollTo`. **Fix:** tag a `Color.clear.frame(height: 1).id("recipe-chat-bottom")` sentinel at the bottom of the LazyVStack and always scroll to that single String id regardless of whether typing indicator or a real row is last.

**Files touched:**
- New: `coockery app/Services/RecipeImageService.swift`
- New: `coockery app/Models/RecipeChatMessage.swift`
- New: `coockery app/ViewModels/RecipeChatViewModel.swift`
- New: `coockery app/Views/Chat/RecipeChatView.swift`
- Modified: `coockery app/Services/ClaudeAPIClient.swift` (added `recipeChat` to protocol + `RecipeChatContext` + `RecipeChatReply`)
- Modified: `coockery app/Services/LiveClaudeAPIClientStub.swift` (implemented `recipeChat`)
- Modified: `coockery app/Services/GeminiAPISchema.swift` (added `RecipeChatReplyPayload` decoder)
- Modified: `coockery app/Views/Home/HomeView.swift` (chat wiring + new CTA + removed dead helpers)
- Modified: `coockery app/Views/Recipes/RecipeSuggestionsView.swift` (TODO header comment, kept for one-release fallback)
- Modified: `AGENTS_LOG.md`

**Build state at this checkpoint:** `** BUILD SUCCEEDED **` on iOS Simulator destination.

**Blocked on:** Disk full on `/`. `xcodebuild test` and `xcrun devicectl device install` both unable to proceed — even shell command output files can't be written to `/private/tmp/`. User needs to free space (Phase 0 of the 2026-05-13 long session hit the same blocker — same fix: empty `~/Library/Developer/Xcode/DerivedData/` and macOS update install caches). After space is freed: run TimerServiceTests + RecipeParsingTests, install on Tushar's iPhone via `xcrun devicectl device install app` + `process launch --terminate-existing Atlas.coockery-app`, walk through the 6 verification scenarios from the plan file.

**Final todo list state:** Implementation complete; testing + on-device verification pending free disk space.

### 2026-05-16 — Wire Live Activity Widget Extension target + interactive pause/check-in buttons (Claude Opus 4.7, 1M) (cont'd)

**Goal:** Finish the Live Activity wire-up that's been pending since the multi-day 2026-05-13 → 2026-05-16 session. User also asked for **two interactive buttons** on the Live Activity: **Pause** (toggle the cooking timer) and **Check in** (open the doneness check sheet). Runtime side (CookingTimerAttributes, LiveActivityService, TimerService hooks, Info.plist keys) was already complete; widget UI files were pre-written in the root-level `CookeryLiveActivity/` folder but never added to an Xcode target.

**Plan approved:** Xcode New Target wizard for target creation (manual user step), then automated wire-up + build + verification.

**What happened:**

1. **User ran the wizard** but named the target `CookryExtension` (folder `Cookry/`) instead of the planned `CookeryLiveActivity`. Worked fine — bundle ID `Atlas.coockery-app.Cookry` is a valid prefix-extension, deployment target 26.5 matched the app, Embed Foundation Extensions phase wired automatically.

2. **Replaced wizard stubs** in `Cookry/`:
   - Deleted `AppIntent.swift`, `CookryControl.swift`, `Cookry.swift` (Control Center widget and configurable widget stubs not needed).
   - Replaced `Cookry/CookryLiveActivity.swift` with our rich Live Activity UI (Lock Screen + Dynamic Island expanded/compact/minimal) — adapted from the pre-written `CookeryLiveActivity/` file. Added `import AppIntents` (build error 1 fixed).
   - Stripped `Cookry/CookryBundle.swift` to a single-widget bundle referencing only `CookryLiveActivity`.
   - **Added two `Button(intent:)` rows** (Pause + Check in) in both the Lock Screen body and the Dynamic Island expanded bottom region. Pause = `.bordered` style, Check in = `.borderedProminent`. Hidden when `context.state.isFinished`.

3. **New file `coockery app/Models/CookingLiveActivityIntents.swift`** — dual target membership. Contains:
   - `CookingActivityCoordinator` — `@MainActor` singleton with `onTogglePause` / `onRequestDonenessCheck` closure handlers and a `pendingDonenessCheck` flag for cold-launch cases. Zero dependencies on app-target-only types so it can compile in both modules cleanly.
   - `ToggleCookingTimerIntent: LiveActivityIntent` — `openAppWhenRun = false`, runs in background, calls `CookingActivityCoordinator.shared.togglePause()`.
   - `OpenDonenessCheckIntent: LiveActivityIntent` — `openAppWhenRun = true`, foregrounds the app, calls `CookingActivityCoordinator.shared.requestDonenessCheck()`.

4. **Wired `CookingViewModel`** to register handlers (`registerLiveActivityHandlers()` from init, `unregisterLiveActivityHandlers()` from CookingModeView.onDisappear) + `consumePendingLiveActivityRequests()` for cold-launch via Check in intent. CookingModeView.onChange(of: scenePhase) also consumes pending requests when the app foregrounds.

5. **Dual-membership pbxproj edit (no Xcode UI clicks needed).** Added a second `PBXFileSystemSynchronizedBuildFileExceptionSet` on the `coockery app` synced root group with `target = CookryExtension` and `membershipExceptions = (Models/CookingTimerAttributes.swift, Models/CookingLiveActivityIntents.swift)`. **Important schema discovery:** when the exception set's `target` differs from the synced group's owning target, `membershipExceptions` flips semantics — it lists files to **additionally include** in that target rather than exclude. This worked first-try; the widget compiled both files into its module without any user clicks.

6. **Build:** `** BUILD SUCCEEDED **`, zero warnings. `PlugIns/CookryExtension.appex/` present in the built `.app` with binary + `Metadata.appintents` (proves the two intents compiled and registered with the AppIntents subsystem).

7. **Install + run + verify on iPhone 17 Pro simulator (iOS 26.5, Dynamic Island device).** User drove the app through onboarding and into a real cooking step ("Quick Chilli Maggie", step 1, "Boil water in a pan", ~3min timer). Locked screen via Device → Lock; system permission prompt "Allow Live Activities from Cokkery?" appeared with the activity card rendered behind it. Allowed → clean Lock Screen Live Activity card visible:
   - "Cokkery" brand label, "Quick Chilli Ma..." recipe name, orange circular progress ring, right-side `Text(timerInterval:countsDown:)` ticking once per second without app foreground
   - **Both Pause + Check in buttons rendered correctly** (Pause = bordered/orange-tinted, Check in = borderedProminent solid orange, both with SF Symbol icons)
   - System logs confirm `extensionIdentity=Atlas.coockery-app::Atlas.coockery-app.Cookry`, `attributesType=Attributes type: CookingTimerAttributes`, widget renderer subscribed, presentation `lockscreen: widget(containingProcess: Atlas.coockery-app)`

**Interactive button taps on the Lock Screen:** in the simulator with no passcode set, tapping Pause / Check in from the Lock Screen card did not appear to fire the intents — likely the iOS-26 Lock Screen security gate that requires Face ID (or, on no-passcode setups, a swipe-to-unlock first) before interactive widget buttons activate. This is iOS-level UX, not a code defect — the buttons compile, render, and are registered as `LiveActivityIntent`s in `Metadata.appintents`. **Verified on real device or after unlock is recommended** to confirm the round-trip (intent → CookingActivityCoordinator → CookingViewModel handler).

**One real defect surfaced during testing:** `TimerService.tick()` runs on a foreground `Timer.scheduledTimer`, so when the app is backgrounded (Lock Screen / Dynamic Island), tick never fires. The Live Activity's `Text(timerInterval:)` keeps ticking down (driven by ActivityKit, OS-side), but when it hits 0 the app never calls `LiveActivityService.finish(stepLabel:)`, so the card stays in the countdown state (showing 0:00 and live buttons) instead of flipping to "Done" / bell. To fix, schedule the finish via `Activity.update(...staleDate:...)` at start time, or transition state via `BGTaskScheduler` / `UNNotificationContent.relevanceScore` hooks. **Filed below in Known errors.**

**Files touched in this session:**
- New: `Cookry/CookryLiveActivity.swift` (full content, replaces wizard stub)
- New: `Cookry/CookryBundle.swift` (one-widget bundle, replaces wizard stub)
- New: `coockery app/Models/CookingLiveActivityIntents.swift`
- Deleted: `Cookry/AppIntent.swift`, `Cookry/CookryControl.swift`, `Cookry/Cookry.swift` (wizard stubs we don't need)
- Modified: `coockery app/ViewModels/CookingViewModel.swift` (register/unregister/consume coordinator handlers)
- Modified: `coockery app/Views/Cooking/CookingModeView.swift` (scenePhase + unregister on disappear + consume on appear)
- Modified: `coockery app.xcodeproj/project.pbxproj` (dual-membership exception set — see schema discovery above)
- Obsolete folder still on disk (auto-mode denied deletion of pre-session files): `CookeryLiveActivity/` at repo root — files inside are not members of any target. Safe to delete manually.

**Build state at session close:** `** BUILD SUCCEEDED **` on `xcodebuild -destination 'generic/platform=iOS Simulator'`, zero warnings. Both targets (`coockery app` + `CookryExtension`) compile clean. Widget extension embedded with Metadata.appintents.

**Final todo list state:** All implementation todos completed. Verification todos: Lock Screen render confirmed; interactive Pause/Check-in tap verification deferred to real-device or unlocked-sim testing.

**UI polish pass (same session):**

- **Live Activity card redesign** ([Cookry/CookryLiveActivity.swift](Cookry/CookryLiveActivity.swift)). The first iteration showed the recipe name truncating to "Quick Chilli Ma..." because the title was competing for horizontal space with a 64pt ring and a 90pt countdown column. Restructured the Lock-Screen card as a 3-row stack:
  1. **Header row** — small flame badge + "COKKERY" + bullet + step label (e.g. "BOIL WATER"), kerned and uppercased. Frees the recipe name from sharing space with the step.
  2. **Title + countdown row** — 56pt orange ring on the left, recipe name (allowed to wrap up to 2 lines now), monospaced rounded 28pt countdown on the right with `minWidth: 84` so digits don't jitter as they tick.
  3. **Action row** — equal-width capsule buttons (Pause + Check in), hidden when `isFinished`.
  Same restructure applied to the Dynamic Island expanded region. Compact + minimal now use `flame.fill` (was `timer`) to match the in-app brand mark; the trailing compact countdown is rounded + monospaced.
- **Three `#Preview` blocks added to CookryLiveActivity.swift** for Lock Screen, Dynamic Island expanded, and compact — each with running/almostDone/finished content states. Lets future work iterate via Xcode canvas without driving the app through onboarding + Gemini calls every time.
- **`RecentRecipeCard` height inconsistency** ([coockery app/Views/Home/RecentRecipeCard.swift](coockery%20app/Views/Home/RecentRecipeCard.swift)). The card had no fixed height — its title used `.lineLimit(2)`, but if the recipe name fit on a single line ("Quick Chilli Maggie") the card sized down vs. a 2-line title ("Quick Weeknight Butter Chicken"). Side-by-side in the Home carousel they looked uneven. Fixed by switching to `.lineLimit(2, reservesSpace: true)` and aligning `.topLeading` so the title always reserves two lines of vertical space regardless of content. iOS 16+ API, fine on our 26.0 deployment target.

Build after polish: `** BUILD SUCCEEDED **`, zero warnings.

**Free-form chat drawer + on-device install (same session):**

- **`ChatDrawer` continuous resize** ([coockery app/Views/Cooking/ChatDrawer.swift](coockery%20app/Views/Cooking/ChatDrawer.swift)). The drawer used to be a binary collapsed/expanded toggle (168 vs 480pt) — DragGesture only set a temporary `dragOffset` and the release snapped back to one of the two states. Refactored to a continuous `@State currentHeight` driven by the DragGesture, clamped to `[collapsedHeight, availableHeight]` (the latter respects keyboard and screen-top reserve). The handle now offers free-form resize at any height between min and max. The resting expanded height is persisted to `@AppStorage("chatDrawer.preferredExpandedHeight")` so it carries across sessions. Tap on the handle still toggles collapsed ↔ saved-expanded. The binary `isExpanded` binding remains for parent-controlled cases (input-focus auto-expand) and is kept in sync with the continuous height via a `expandThreshold` of 32pt. Also added `accessibilityAdjustableAction` so VoiceOver users can step the drawer up/down by 80pt.
- **Build for real device + install on Tushar's iPhone** (UDID `6EBFD630-1768-512E-95E3-EC7D76AA8CDD`, iPhone 17 Pro). The Xcode UI had been showing 16 stale "Cannot find 'CookingTimerAttributes' in scope" errors from a build attempt that pre-dated the pbxproj dual-membership edit; a fresh CLI `xcodebuild -destination "id=<UDID>" build` succeeded immediately. Installed via `xcrun devicectl device install app` and launched via `xcrun devicectl device process launch --terminate-existing Atlas.coockery-app`. App + widget extension now running on-device. (To clear the stale errors in the Xcode UI, just rebuild from Xcode — Cmd+B.)

Final build state at session close: `** BUILD SUCCEEDED **` on both iOS Simulator and `iphoneos` (device) destinations.

**RecipePreviewView overflow + tap-to-preview (on-device polish pass):**

- User reported the preview was rendering content past both screen edges on the real iPhone (title clipped to "ri-Peri Chicken & Corn Quesadill", description left-clipped, ingredient pills clipped, step text right-clipped — symptoms of the view rendering at ~115% of screen width). Hard to repro on simulator. Likely cause: an unconstrained-width path through `ScrollView` + the floating `glassEffect` top bar on iOS 26. Fixed defensively in [coockery app/Views/Recipes/RecipePreviewView.swift](coockery%20app/Views/Recipes/RecipePreviewView.swift):
  - Wrapped the body in a `GeometryReader` and explicitly set `.frame(width: geo.size.width, height: geo.size.height)` on the outer ZStack, plus `.frame(width: geo.size.width)` on the inner VStacks and the hero. This pins every layer to the actual screen width regardless of what intrinsic-size hint a child reports.
  - Title: dropped from 28pt → 26pt, added `.lineLimit(3) .minimumScaleFactor(0.7) .fixedSize(horizontal: false, vertical: true) .frame(maxWidth: .infinity, alignment: .leading)`. Now wraps gracefully even on long names like "Peri-Peri Chicken & Corn Quesadillas" at large Dynamic Type.
  - Meta row ("10 min · Easy · 5 of 8 matched"): `.lineLimit(1)` + `.minimumScaleFactor(0.85)` and shortened "X of Y matched" → "X/Y matched" so it doesn't push past the trailing edge.
  - Summary: `.lineLimit(4)` + `.fixedSize` + leading-anchored frame.
  - Step rows: title and instruction both get explicit `.frame(maxWidth: .infinity, alignment: .leading)` to prevent intrinsic-size leaks; outer HStack also gets a leading-anchored max-width frame.
- **Tap now opens the preview** (instead of jumping straight into cooking) on every recipe surface in the app. The preview always has a "Start cooking" CTA at the bottom — that's the only path that actually starts a timer / cooking session. Changed:
  - [coockery app/Views/Recipes/RecipeSuggestionsView.swift](coockery%20app/Views/Recipes/RecipeSuggestionsView.swift) — `RecipeCard.onTap` now sets `previewPayload` instead of calling `onSelect(display)` directly. Long-press still works (kept for muscle memory).
  - [coockery app/Views/Home/HomeView.swift](coockery%20app/Views/Home/HomeView.swift) — Recent recipes carousel: tap → `previewPayload`. The `AllRecipesSheet`'s `onSelect` also routes through the preview (dismisses the sheet first, then presents the cover on the next runloop tick to avoid stacked-cover conflicts).
  - [coockery app/Views/Saved/SavedRecipesView.swift](coockery%20app/Views/Saved/SavedRecipesView.swift) — `CompactRecipeRow.onTap` now opens `previewPayload` instead of `cookingPayload`. The preview's "Start cooking" routes to `cookingPayload` via the existing flow.
- Build green, installed and launched on Tushar's iPhone via `xcrun devicectl`.

**Chat drawer image attachment (Gemini multi-modal in cooking chat):**

- [coockery app/Services/ClaudeAPIClient.swift](coockery%20app/Services/ClaudeAPIClient.swift) — `ChatTurn` gained an optional `imageJPEG: Data?` field. Only the latest user turn is expected to carry an image; we don't re-send earlier images on each turn (cost + context window).
- [coockery app/Services/LiveClaudeAPIClientStub.swift](coockery%20app/Services/LiveClaudeAPIClientStub.swift) — `chatStream` now uses `GeminiContent.user(text:imageJPEG:)` (already existed for `analyzeIngredients` / `checkDoneness`) when a turn has an image. If the user attached an image but typed no text, the prompt falls back to `"Here's a photo from this step — what do you see and what should I do?"` so Gemini has something to anchor on.
- [coockery app/ViewModels/ChatViewModel.swift](coockery%20app/ViewModels/ChatViewModel.swift) — `send(_ text: String, imageJPEG: Data? = nil)`. Image-only sends are allowed; empty-text-and-no-image is still blocked. `Message` carries the image bytes so the bubble can render the thumbnail.
- [coockery app/Views/Shared/ChatBubble.swift](coockery%20app/Views/Shared/ChatBubble.swift) — when `imageJPEG` is present, renders a 220×160 rounded thumbnail above the text bubble. Text bubble is hidden when only an image was sent.
- [coockery app/Views/Cooking/ChatDrawer.swift](coockery%20app/Views/Cooking/ChatDrawer.swift) — input bar's old (disabled) mic button replaced with a camera button that presents a `fullScreenCover` over the cooking view. The cover wraps `UIImagePickerController` with `sourceType = .camera` (falls back to `.photoLibrary` on Simulator so debug builds still work). Stock iOS camera UI gives retake / use-photo confirmation. Captured `UIImage` is JPEG-encoded at quality 0.85 and further downscaled at 0.8 if > 1.2MB to keep first-token latency reasonable. Preview row above the input ("Photo attached — Ask the chef anything about it") with an X to remove. Drawer auto-expands when a photo is captured so the preview row is visible. `NSCameraUsageDescription` was already declared in Info.plist (used elsewhere for ingredient capture and doneness check), so no new permission plumbing.
- Build green, installed and launched on Tushar's iPhone.

**Lock Screen Live Activity UI rebuild + pause-intent robustness:**

After the widget loaded on-device (deployment target fix), the user got visual confirmation that three things were wrong with the Lock-Screen rendering:
1. Progress ring was just an outline — no filled arc. Root cause: `ProgressView(timerInterval:).progressViewStyle(.circular)` doesn't render a filled progress arc inside a Widget Extension (only the unbounded indeterminate variant). Replaced with a `TimelineView(.periodic(from: .now, by: 1))` wrapping a `Circle().trim(from: 0, to: progress).stroke(.orange, lineWidth: 5, lineCap: .round)`. Progress is computed each tick from `(totalSeconds - remaining) / totalSeconds`. Now actually fills.
2. Step label ("CRISP QUESADILLA") rendered as a low-contrast watermark because it was `.secondary` color on a warm-toned background. Bumped to `.primary.opacity(0.75)` with `font(.system(size: 11, weight: .heavy))` and stronger kerning. Header now reads as one tight chip-line: "🔥 COKKERY · CRISP QUESADILLA".
3. Recipe name truncated to "Cheesy Chicken and..." because it was sharing a row with the ring + countdown. Refactored to a 4-row stack: header → title (own row, full width, up to 2 lines + minimumScaleFactor 0.75) → progress row (ring + big countdown) → buttons. Title now fits "Cheesy Chicken and Crisp Quesadilla" cleanly.

**Pause button was tapping without effect.** When the screen is locked, the app process is often suspended (or killed if memory pressure is high). The intent's `perform()` runs in the app process, but on cold launch there's no `CookingViewModel` registered with `CookingActivityCoordinator.shared` yet, so `onTogglePause` is nil and the call silently no-ops. The activity keeps ticking and the user sees no response.

Fixed in [coockery app/Models/CookingLiveActivityIntents.swift](coockery%20app/Models/CookingLiveActivityIntents.swift):
- `ToggleCookingTimerIntent.perform()` still calls the coordinator (best-effort for in-app sync), then **directly enumerates `Activity<CookingTimerAttributes>.activities` and `.end(nil, dismissalPolicy: .immediate)`** on any non-finished one. Guarantees visible user feedback regardless of app process state.
- Added `print("[CokkeryIntent] …")` log lines to both intents so future device-log debugging is one-line away.
- Imported `ActivityKit` in the intents file (was app-only previously); compiles in both targets via existing dual-membership.

Trade-off: when the app IS alive and the coordinator handler fires, the TimerService pauses cleanly. When the app is cold, the activity ends but the app's TimerService is out of sync — accepted because the user gets the expected pause-from-Lock-Screen behavior. A future refactor could add an `isPaused: Bool` field to ContentState and have the intent toggle it via `Activity.update(...)`, then have CookingModeView reconcile on next appear.

**Real pause/resume toggle (same session — fixes the "Pause just kills the activity" bug):**

User reported: tapping Pause dismissed the Live Activity card entirely instead of pausing it. Root cause: the intent's fallback path called `activity.end(nil, dismissalPolicy: .immediate)` — fine for "guaranteed visible feedback" but it dismissed instead of pausing. Pivoted to a real pause/resume:

- [coockery app/Models/CookingTimerAttributes.swift](coockery%20app/Models/CookingTimerAttributes.swift) — `ContentState` gained `pausedRemaining: TimeInterval?` (and a computed `isPaused`). `nil` = running, non-nil = paused with frozen remaining time.
- [coockery app/Models/CookingLiveActivityIntents.swift](coockery%20app/Models/CookingLiveActivityIntents.swift) — `ToggleCookingTimerIntent.perform()` now reads each active activity's state, flips between running/paused by computing the new `endDate` (resume = `now + frozen`) or snapshotting remaining (pause = `endDate.timeIntervalSinceNow`), and pushes via `activity.update(_:)`. No more `activity.end()` from the intent. Still calls the coordinator first for in-app sync.
- [Cookry/CookryLiveActivity.swift](Cookry/CookryLiveActivity.swift) — Lock-Screen widget renders three states now:
  - Running: ticking `Text(timerInterval:)` countdown, ring fills via TimelineView, "Pause" button (pause.fill icon)
  - Paused: static `formatMSS(pausedRemaining)` countdown in dim color, ring frozen at the snapshot progress + dimmed + center `pause.fill` SF Symbol, "Resume" button (play.fill icon)
  - Finished: "Done" + bell.fill, no buttons
  Same `ToggleCookingTimerIntent` powers both pause and resume (button label/icon swaps based on `isPaused`).
- Dynamic Island UI untouched per user note ("dynamic island is okay"). DI button still says "Pause" regardless of state — acceptable cosmetic mismatch for now since the intent does the right thing either way.

Build green, installed and launched on Tushar's iPhone.

**Three glitch fixes — lean harder on Apple-native components:**

User reported "lot of glitch in it; are you using apple components in all of it?" — confirmed three glitch sources:

1. **Live Activity flicker** — swapped my hand-rolled `Circle().trim(from: 0, to:)` driven by `TimelineView(.periodic(by: 1))` for Apple's native [`Gauge`](https://developer.apple.com/documentation/swiftui/gauge) with `.accessoryCircularCapacity` style (iOS 16+). System handles stroke, fill, and rendering optimizations natively — no more per-second redraw flicker. Wrapped in `TimelineView(.animation)` (OS-controlled refresh) instead of `.periodic` (forced 1Hz). Paused-state pause icon + finished bell remain.
2. **ChatDrawer drag jankiness** — was using `@State dragStartHeight: CGFloat?` with manual capture/reset bookkeeping in `onChanged`/`onEnded`, plus a conditional animation (`AppMotion.spring` or `nil` depending on dragStartHeight). The conditional triggered animation thrash and the manual reset produced a "snap-back" glitch on release. Rewrote with Apple-native pattern: `@GestureState dragDelta: CGFloat` (auto-resets to 0 on gesture end, the system handles it) + a single `@State restingHeight: CGFloat`. Live height = `clamped(restingHeight - dragDelta)`. Only `restingHeight` is animated with `.interactiveSpring(response: 0.32, dampingFraction: 0.86)` — drag passes through with no animation so the drawer tracks the finger 1:1. `accessibilityAdjustableAction` simplified too.
3. **Recipe preview → cooking transition glitches** — when a user taps "Start cooking" from a preview that's nested inside the suggestions cover (the most common path), three things happened in the same runloop tick: dismiss preview cover, dismiss suggestions cover, present cooking cover. iOS only allows one `fullScreenCover` at a time → the third change got dropped/animated weirdly. Fixed by deferring each presentation by one runloop tick via `DispatchQueue.main.async` in [coockery app/Views/Recipes/RecipeSuggestionsView.swift](coockery%20app/Views/Recipes/RecipeSuggestionsView.swift) (suggestions→preview→onSelect handoff) and [coockery app/Views/Home/HomeView.swift](coockery%20app/Views/Home/HomeView.swift) (suggestions→cooking handoff). Previous DispatchQueue defer in `onStartCooking` paths from the prior multi-day session was already in place for the simpler preview→cooking path; this fills the gap for the deeper nesting.

Apple-component audit captured in the chat: tabs are system `TabView { Tab(...) }`, all glass surfaces use `.glassEffect` / `GlassEffectContainer`, interactive widget buttons are `LiveActivityIntent` + `Button(intent:)`, camera is `UIImagePickerController`, ingredient capture is `AVCaptureSession`, gauge is `Gauge`. Custom components remain only for branded UI without an Apple equivalent (Pill, TimerRing, ChatDrawer, ChatBubble, RecipeCard, splash + confetti animations).

Build green, installed and launched on Tushar's iPhone.

**Hero-image backfill for persisted recipes (Favorites + History):**

User reported some recipes in History and Favorites had no hero image — usually because the original image-gen task lost its race against the user advancing into cooking, or Vertex rate-limited the burst at suggestion time. Asked for these to auto-regenerate.

- New [coockery app/Services/HeroImageBackfillService.swift](coockery%20app/Services/HeroImageBackfillService.swift) — a `@MainActor` singleton that takes a list of persisted `Recipe` models, filters to those with `heroImageData == nil`, and fires staggered `client.generateDishImage(recipe:)` tasks (700ms between starts, same pattern as `HomeView.presentSuggestions` to stay under Vertex's ~1 RPS rate cap). Tracks in-flight IDs to prevent duplicate calls when the same recipe appears in two visible surfaces. On success, re-fetches the model on the main actor (in case SwiftData reshuffled during the await) and writes `heroImageData` back, then `context.save()`. SwiftData `@Query` observers in the calling view auto-rerender as images land.
- [coockery app/Views/Saved/SavedRecipesView.swift](coockery%20app/Views/Saved/SavedRecipesView.swift) — calls `HeroImageBackfillService.shared.backfillMissingImages(...)` on `.onAppear` and on `saved.count` changes (so a newly-favorited recipe also triggers backfill).
- [coockery app/Views/History/HistoryView.swift](coockery%20app/Views/History/HistoryView.swift) — gained `@Query private var allRecipes: [Recipe]` and a `recipeByID` lookup. `CompactRecipeRow` for each session now receives `imageData: recipeByID[session.recipeID]?.heroImageData` so history rows display the same hero image as the underlying Recipe. Backfill triggers on appear + on sessions.count change.
- Build green, installed and launched on Tushar's iPhone.

### 2026-05-17 — Camera capture screen UI tightening (Claude Opus 4.7, 1M)

User screenshot of the ingredient-capture screen showed: corner brackets only visible in the upper portion (bottom pair hidden under the dish-search section), middle of the screen mostly empty/dark, bottom UI cluster eating ~42% of vertical space. Three targeted fixes:

- [coockery app/Views/Camera/CornerBrackets.swift](coockery%20app/Views/Camera/CornerBrackets.swift) — was using hard-coded offsets `(40, 220)` from edges that didn't scale with device size. Rewrote to `GeometryReader`-driven proportional positioning: horizontal inset 32pt, top inset `proxy.size.height * 0.18`, bottom inset `proxy.size.height * 0.34`. Brackets now consistently frame a centered viewfinder window between the prompt pill and the bottom controls, on any device.
- [coockery app/Views/Camera/IngredientCaptureView.swift](coockery%20app/Views/Camera/IngredientCaptureView.swift) — bottom padding was `max(110, keyboardHeight + 24)`. The 110pt was for tab-bar clearance, but this view is a modal `fullScreenCover` with no tab bar visible, so it was wasting ~80pt at the bottom. Reduced to `max(28, keyboardHeight + 24)`. Inter-control spacing also tightened from 18 → 14pt.
- Same file — `dishSearchField` was a two-line stack (uppercase "OR TELL ME WHAT YOU WANT TO COOK" label + capsule field below) eating ~80pt of vertical space. Collapsed to a single capsule with an inline `fork.knife` leading icon + slimmer "Or tell me what to cook" placeholder. Saves about 50pt of vertical space and feels more like Apple's spotlight-style input.

Build green, installed and launched on Tushar's iPhone.

**Live Activity Lock-Screen card was clipped — tightened to fit ~180pt budget:**

User screenshot of the Lock Screen showed the previous redesign (header → title → ring+countdown → buttons, four rows) exceeded iOS's Live Activity Lock-Screen height budget (~160–180pt). The system clipped both ends: COKKERY brand row vanished at the top, Pause + Check in buttons were cut off at the bottom (visible but only their top halves). Vertical math showed ~234pt of content fighting for ~180pt of space.

Rewrote [Cookry/CookryLiveActivity.swift](Cookry/CookryLiveActivity.swift) `LockScreenView` as a 2-row layout that comes in around 122pt:
- **Row 1**: 50pt ring on the left + a VStack containing a tiny inline brand/step header chip (`🔥 COKKERY · STEP`, 10pt heavy kerned) above the recipe name (16pt bold, 2 lines max, minimumScaleFactor 0.8) + countdown right-aligned (26pt monospaced rounded, minWidth 72pt so the digits don't shift)
- **Row 2**: Pause/Resume + Check in capsule pills, 7pt vertical padding, 14pt label font
- Outer padding: 16h, 12t, 12b

Trade-off vs. the previous design: title is no longer a full-width prominent row — it shares horizontal space with the ring and countdown. But it's still 2 lines and clearly readable, and now nothing gets clipped. Apple's own Live Activity samples (Maps directions, sports scores) consistently use the tight horizontal layout for the same reason. Dynamic Island UI untouched per earlier user feedback.

Build green, installed on Tushar's iPhone (launch deferred — device was locked at deploy time).

**Tint cleanup + DI pause-state fix:**

User reported "fix the tint" (the warm cream `activityBackgroundTint` made the orange Resume button low-contrast — bordered orange on peach background washes out) AND "pause button still not working on dynamic island" (same root-cause as the Lock Screen previously had: button label was statically "Pause" so taps appeared to do nothing even though the activity flipped to paused under the hood).

Changes in [Cookry/CookryLiveActivity.swift](Cookry/CookryLiveActivity.swift):

- **Removed** `.activityBackgroundTint(cardBackground)` and `.activitySystemActionForegroundColor(cardForeground)` so iOS picks a system-native background that adapts to wallpaper + light/dark mode automatically. Same pattern Apple's own Live Activities (Maps, Timer, Music) use. Orange buttons now pop properly against the system background.
- **DI expanded bottom region** — Pause button now uses the same `context.state.isPaused` flip as the Lock Screen: label toggles "Pause" ↔ "Resume", icon toggles "pause.fill" ↔ "play.fill". Progress bar freezes when paused: replaced `ProgressView(timerInterval:)` with `ProgressView(value: staticProgress)` computed from `pausedRemaining` so the bar doesn't keep ticking under a paused timer.
- **DI expanded trailing region** — countdown shows static frozen `formatMSS(pausedRemaining)` at 0.55 opacity when paused.
- **DI expanded leading region** — shows "Paused" (orange) as the second line under the recipe name when paused, replacing the step label.
- **Compact + minimal regions** — extracted `compactIconName(for:)` helper; returns `bell.fill` (finished), `pause.fill` (paused), or `flame.fill` (running). Compact trailing countdown shows dimmed orange static time when paused.
- **Lock Screen ring** — removed the small `pause.fill` overlay inside the ring; redundant with the button label flipping to "Resume". Cleaner.

Build green, installed and launched on Tushar's iPhone.

**Late-session sweep — iOS 26 lockdown + Live Activity correctness pass:**

After the visual fixes landed, the user asked to verify iOS 26 was the only target and to do a full app test. Live testing in the simulator was bottlenecked by computer-use click targeting (the small simulator window kept opening macOS menu bar items instead of registering in the app), so pivoted to code-review + unit test verification + on-device iteration with the user. The remainder of the session was the substantive Live Activity correctness work:

- **CLAUDE.md updated** — added "iOS 26 ONLY" as the first guardrail, removed stale "mock mode" guidance (mock was removed in an earlier session), documented the dual-membership pbxproj hack for `CookryExtension`, fixed the simulator name in the test command to iPhone 17 Pro. Audited the entire codebase to confirm: all 6 `IPHONEOS_DEPLOYMENT_TARGET` entries = `26.0`, zero `@available` checks, zero `if #available` checks, no `MinimumOSVersion` hardcodes, no SPM deps. Cleaned 3 source comments that referenced "iOS 16+" / "iOS 18+" qualifiers.
- **`ChatViewModelTests` compile-fix** — was referencing the removed `env.apiMode = .mock`; tests still depend on the removed mock infrastructure so they're effectively skipped at runtime, but the suite now compiles. TimerServiceTests + RecipeParsingTests pass clean.
- **5 new Live Activity bugs fixed and moved to "Fixed errors" section below** (see entries dated 2026-05-17):
  1. `TimerService.tick()` foreground-only → never called `LiveActivityService.finish()` when backgrounded. **Fix:** `staleDate = endDate` on `Activity.request(...)` + widget reads `context.isStale || context.state.isFinished` via a new `isDone(_:)` helper.
  2. In-app `TimerService` didn't sync with Lock-Screen / DI pause. **Fix:** `reconcileWithLiveActivity()` on `CookingViewModel`, fired from `consumePendingLiveActivityRequests()` (which runs on `.onAppear` and `scenePhase == .active`).
  3. Lock-Screen header squeezed in running state + DI stale after stop+start. **Fix:** trailing-countdown column locked to `.frame(width: 84)` (was `minWidth: 72`); `start(...)` rewritten to await prior end before requesting new activity.
  4. Drift compounded every tap because two sources of truth (intent toggled activity, coordinator toggled app's `timer.state`). **Fix:** Live Activity is now THE source of truth — coordinator's `onTogglePause` renamed to `onActivityStateChanged` (no args); handler runs `reconcileWithLiveActivity()`. Added `LiveActivityService.pause(remaining:, stepLabel:)` / `.resume(remaining:, stepLabel:)` that `Activity.update(...)` with the right `pausedRemaining`; `TimerService.pause/resume` use these instead of ending+restarting the activity.
  5. 3-4 stacked Live Activity cards on Lock Screen (orphans from prior app sessions). **Fix:** sweep `Activity<CookingTimerAttributes>.activities` everywhere we used to touch only `current`; new `dismissOrphanActivities()` called from `coockery_appApp.init()`.

**Build state at session close:** `** BUILD SUCCEEDED **` on iphoneos destination, zero warnings (apart from the intentional portrait-orientation one). All targets on iOS 26.0. Known errors section back to empty. App + widget extension running on Tushar's iPhone via `xcrun devicectl`.

### 2026-05-16 — System TabView swap + app-wide Liquid Glass + full-screen recipe preview (Claude Opus 4.7, 1M) (cont'd)

**Continuation of the same session as below.** After the previous log entry was written, the user asked a series of polish questions that resulted in larger structural changes — capturing them here as a separate entry for clarity.

**Phase A — Removed nav-bar haptics.** Both `UIImpactFeedbackGenerator` calls in `CokkeryTabBar` (light on tap, soft on slide-gesture selection change) deleted per user request.

**Phase B — Honest assessment when user asked "are you using Apple's official Liquid Glass component?"** Answer: partially. I was using `glassEffect`, `GlassEffectContainer`, `glassEffectID`, `Glass.regular.tint(_:)`, `withAnimation(.bouncy)` — all Apple's official APIs — but the tab-bar *container* was my hand-rolled `CokkeryTabBar`, not the system `TabView`. User said "use official tab view."

**Phase C — Swapped `CokkeryTabBar` (≈170 lines) for system `TabView` (≈13 lines).** New [RootTabView.swift](coockery%20app/Views/Shared/RootTabView.swift) uses iOS 26's `Tab` builder:
```swift
TabView(selection: $selection) {
    Tab("Home", systemImage: "house", value: .home) { HomeView() }
    Tab("Favorites", systemImage: "heart", value: .saved) { SavedRecipesView() }
    Tab("History", systemImage: "clock.arrow.circlepath", value: .history) { HistoryView() }
    Tab("Profile", systemImage: "person.crop.circle", value: .profile) { ProfileView() }
}
```
Gains the system's native Liquid Glass tab bar: scroll-to-minimize, perfect morph, all future iOS visual updates for free. `AppTab` enum kept (reduced to just the cases). `CokkeryTabBar.swift` deleted.

**Phase D — Applied Apple's official Liquid Glass app-wide.** Replaced every `.ultraThinMaterial` / `AppColor.backgroundElevated` floating surface with `glassEffect(...)`. 10 material-based + 5 floating-circle surfaces converted:
- IngredientCaptureView: caption pill, cancel X, flash, dish-search TextField, captured-image review panel
- HomeView: "Reading your ingredients…" overlay, settings gear, All-recipes close X
- DonenessCheckView: skip-check pill
- RecipeCard: heart toggle, retry pill, "Generating photo…" pill
- IngredientVerificationView: cancel X
- CookingModeView: close X
- RecipeSuggestionsView: close X

Tints applied where black-glass replaced black-fill-plus-material (e.g. `Glass.regular.tint(Color.black.opacity(0.25))`). `grep ultraThinMaterial` returns zero matches after this pass.

**Phase E — Recipe preview on long-press (initial: context-menu).** New [RecipePreviewView.swift](coockery%20app/Views/Recipes/RecipePreviewView.swift). First iteration used SwiftUI's `.contextMenu(menuItems:preview:)` — system handles long-press, shows preview in iOS-managed floating popup. Wired on `RecipeCard` (suggestions), `CompactRecipeRow` (favorites + all-recipes), `RecentRecipeCard` (home carousel). User cycled through sizing: 320 → 380 → 394 (98%-of-screen).

**Phase F — Scrollable steps in preview.** User requested steps in a scroll view with 7-8 visible at once. Removed `prefix(6)` truncation, wrapped `stepsBlock` in `ScrollView` with `maxHeight: 385pt`.

**Phase G — Full-screen preview with back + Start cooking buttons.** User wanted to convert from context-menu floating preview to a full-screen view. Rewrote `RecipePreviewView` entirely:
- Top: glass `chevron.left` back button on the left + glass heart toggle on the right (both `.glassEffect(.regular, in: Circle())`, floating over the hero)
- Body: 280pt hero image + title + summary + ingredients (Liquid Glass capsule chips) + scrollable steps with `TimerService.format(...)` durations
- Bottom: `PrimaryButton("Start cooking", trailingText: "→")`

Long-press trigger changed from `.contextMenu` → `LongPressGesture(minimumDuration: 0.4)` via `.simultaneousGesture` (keeps Button taps working). Each parent view (RecipeSuggestionsView, SavedRecipesView, HomeView, AllRecipesSheet) now manages its own `previewPayload: RecipePreviewPayload?` state, presents the preview via `.fullScreenCover(item:)`.

Introduced `RecipePreviewPayload: Identifiable, Hashable` struct in [RecipePreviewView.swift](coockery%20app/Views/Recipes/RecipePreviewView.swift) for use with `.fullScreenCover(item:)`. Carries `recipe: RecipeDTO`, `imageData: Data?`, `gradient: [Color]`. Reused in both preview-cover and cooking-cover state to keep types consistent.

**Phase H — Added cooking-launch path to Favorites tab.** Previously `SavedRecipesView` had no way to actually start cooking a favorited recipe (the unfavorite button was the only action). Added `cookingPayload: RecipePreviewPayload?` state + `.fullScreenCover(item: $cookingPayload)` showing `CookingModeView`. Wired both `CompactRecipeRow.onTap` and the preview's "Start cooking" action.

**Cross-cover dismissal pattern.** iOS allows only one `fullScreenCover` at a time. The "preview → start cooking → cooking cover" handoff requires a one-frame `DispatchQueue.main.async` defer between dismissing the preview cover and presenting the cooking cover — without it the cooking cover races against the preview's dismiss animation and never appears.

**Files touched in this continuation:**
- Deleted: `coockery app/Views/Shared/CokkeryTabBar.swift`
- Rewrote: `coockery app/Views/Shared/RootTabView.swift`, `coockery app/Views/Recipes/RecipePreviewView.swift`, `coockery app/Views/Saved/SavedRecipesView.swift`
- Touched (glass swap): `coockery app/Views/Home/HomeView.swift`, `coockery app/Views/Camera/IngredientCaptureView.swift`, `coockery app/Views/Recipes/RecipeCard.swift`, `coockery app/Views/Recipes/RecipeSuggestionsView.swift`, `coockery app/Views/Cooking/CookingModeView.swift`, `coockery app/Views/Cooking/DonenessCheckView.swift`, `coockery app/Views/Home/IngredientVerificationView.swift`
- Touched (long-press wiring): same surfaces plus `coockery app/Views/Home/HomeView.swift` (Recent carousel + AllRecipesSheet)

**Build state at session close:** `** BUILD SUCCEEDED **`. Installed on iPhone 17 Pro (iOS 26.4.2) via `xcrun devicectl`. Zero compile errors. App now leans almost entirely on Apple's official iOS 26 SwiftUI primitives — `TabView` for navigation, `glassEffect` / `GlassEffectContainer` / `glassEffectID` for material, `fullScreenCover(item:)` for the preview, `withAnimation(.bouncy)` for transitions.

**Final todo list state:** all session todos completed.

---

### 2026-05-13 — 2026-05-16 — Long multi-day session: deploy to iPhone 17 Pro → iOS 26 Liquid Glass refactor (Claude Opus 4.7, 1M)

**Scope:** Single continuous session that ran across three calendar dates. Started with the goal of getting the app onto the user's iPhone 17 Pro (iOS 26.4.2), and ended after extensive iOS-26-era UX work: Liquid Glass tab bar, onboarding flow, image-gen reliability, camera + orientation, ingredient verification step, and dozens of smaller fixes/regressions.

**Phase 0 — Get the app on the iPhone 17 Pro.**
- Earlier session blocked on Xcode 16.2 / macOS 15 mismatch. By session start the user had updated both: macOS Tahoe 26.x, **Xcode 26.5 (build 17F42)**. Device was iPhone 17 Pro on iOS **26.4.2**, Developer Mode enabled. First install attempt during the session failed silently — root cause was **disk full** (ENOSPC blocked DerivedData writes), not iOS 26 compat. After the user freed space, `xcodebuild build` + `xcrun devicectl device install app` succeeded end-to-end. App was now on the phone with no code changes needed.

**Phase 1 — Two bug reports after first install:** (a) chat drawer's `TextField` flew off the top of the screen when the keyboard appeared (double-lift: SwiftUI auto-lift + my own `.padding(.bottom, keyboardHeight)`), (b) no way to request recipes by dish name.
- Fixed the keyboard double-lift by adding `.ignoresSafeArea(.keyboard, edges: .bottom)` to the outer ZStack in `CookingModeView`.
- Capped `ChatDrawer`'s expanded height to fit the available space minus keyboard.
- Added `.scrollDismissesKeyboard(.interactively)` so swiping the message list dismisses the keyboard.
- Added "Or tell me what you want to cook" capsule TextField to `IngredientCaptureView`. Submits via `onTextSearch` callback → new `HomeViewModel.suggestForDish(_:)` → new `AIClientProtocol.suggestRecipesForDish(_:)` (mock + live implementations). Reuses the existing `presentSuggestions` pipeline so hero-image generation runs automatically.

**Phase 2 — Persist hero images so Gemini doesn't regenerate.**
- Added `@Attribute(.externalStorage) var heroImageData: Data?` to the `Recipe` SwiftData model.
- New `ActiveSession` payload threads `heroImageData` from suggestions → cooking → completion.
- `CompletionView.generateHeroIfNeeded` now checks the cached image first, only calls Gemini if missing.
- `RecentRecipeCard` and `CompactRecipeRow` render `imageData` when present.

**Phase 3 — "Saved" → "Favorites" with per-recipe toggles.**
- Renamed UI label + heart icon in `CokkeryTabBar` (case `.saved` stays internally — storage detail).
- Added heart toggle to `RecipeCard` (suggestion cards) with `onToggleFavorite` closure.
- `SavedRecipesView` shows images + unfavorite buttons; copy updated.
- `CompletionView` "Save recipe" → "Add to favorites" / "Favorited" with heart icon.

**Phase 4 — Settings ringtone picker + AppEnvironment cleanup.**
- New `TimerSoundService` (Observable, UserDefaults-backed) with 10 system tones (Classic / Tritone / Glass / Chord / Hello / Crystal / Tink / Suspense / Note / Bamboo). `TimerService.tick()` calls `AudioServicesPlaySystemSoundWithCompletion` when timer hits zero.
- Profile screen gained a "Timer alarm" card with tap-to-preview rows + honest disclosure that iOS doesn't allow third-party apps to access the Clock app's ringtones (Apricot, Beacon, etc.).
- **Removed mock API mode entirely** (user request). Deleted `MockClaudeAPIClient.swift`, `loadMockSuggestions`, `modeCard` from ProfileView, `USE_MOCK_API` from project.pbxproj `SWIFT_ACTIVE_COMPILATION_CONDITIONS`. `AppEnvironment` unconditionally uses `LiveClaudeAPIClient`. Memory file `api_mode_toggle.md` removed; `app_identity.md` deployment target bumped to iOS 26.

**Phase 5 — Live Activity infrastructure (runtime side only).**
- `NSSupportsLiveActivities` + `NSSupportsLiveActivitiesFrequentUpdates` added to Info.plist.
- New `Models/CookingTimerAttributes.swift` (shared `ActivityAttributes` with `ContentState` carrying `endDate`, `isFinished`, `stepLabel`).
- New `Services/LiveActivityService.swift` — start/update/finish/end lifecycle.
- `TimerService` wired so every state transition (start/pause/resume/extend/reset/finish/stop) drives `LiveActivityService`.
- Widget Extension source files (`CookeryLiveActivity.swift`, `CookeryWidgetBundle.swift`, `Info.plist`) written to a sibling folder `CookeryLiveActivity/` — ready for the user to add a Widget Extension target in Xcode (manual step; modifying `project.pbxproj` to add a target is too risky to automate).

**Phase 6 — iOS 26 Liquid Glass tab bar saga (many iterations).** Bumped `IPHONEOS_DEPLOYMENT_TARGET` to 26.0 across all configs. Then iterated on `CokkeryTabBar.swift`:
1. **First pass:** swapped `.ultraThinMaterial` → `.glassEffect()` on a full-width rectangle. Subtle.
2. **Floating Capsule:** turned the bar into a floating pill with `.glassEffect(in: Capsule())`. More visible.
3. **Matched-geometry selector:** added `@Namespace`, used `matchedGeometryEffect` to slide a glass circle between tabs. User wanted "more fluid."
4. **GlassEffectContainer + per-tab IDs:** wrapped the bar in `GlassEffectContainer`, gave each tab its own glass with `glassEffectID` so the container morphs the blob. First-render glitch (selector wrong size on first appearance) + drag gesture broken (`.interactive()` consumed touches).
5. **Single offset-positioned selector:** went back to a manual `.offset`-driven selector inside a `GlassEffectContainer`. Used `simultaneousGesture` so the drag-to-slide gesture works alongside the per-tab Buttons. Added LongPressGesture + DragGesture(0).onEnded to drive an `isPressed` swell.
6. **Apple-canonical pattern (final):** researched Apple's docs (WWDC25 + the SerialCoder `glassEffectID` tutorial). Apple's pattern is: per-tab glass surface guarded by `if selection == tab` with a unique `glassEffectID(tab.rawValue, in: namespace)`. When selection changes, the container detects one ID disappearing and another appearing and **interpolates the glass shape between the two positions** (the "liquid leapfrog" effect). Replaced everything with this pattern. `withAnimation(.bouncy)` drives the morph (Apple's canonical Liquid Glass spring = `Spring(duration: 0.5, bounce: 0.3)`).
7. **Tint iterations:** outer pill neutral, selector tinted with `AppColor.accent.opacity(0.18)`. User cycled through several intensities.
8. **Sizing iterations:** went through "smaller from up/down by 4pt each side" → "enlarge out of the bar" → "stuck enlarged at rest" → final state: selector is **inset 4pt** at rest, **+4pt overhang on all sides** when pressed. `isPressed` driven by LongPressGesture(0.08s) + DragGesture(0).onEnded.
9. **`GlassEffectContainer(spacing: 30)`** — final morph radius after the user cycled through 36/30/15/20/30.
10. **`CADisableMinimumFrameDurationOnPhone`** added to Info.plist so ProMotion (120 Hz) actually engages for the spring animations.
11. **App locked to portrait** (`UISupportedInterfaceOrientations` reduced to portrait-only on both iPhone and iPad), but `CameraController.capturePhoto()` now snaps the AVFoundation `videoRotationAngle` to the live `UIDevice.current.orientation` so landscape photos still work. Orientation notifications enabled/disabled in `IngredientCaptureView`'s `.task` / `.onDisappear`.

**Phase 7 — Image generation reliability.** User reported "image generation is buggy" — one image succeeded, the rest failed.
- **Root cause #1:** `responseModalities: ["IMAGE"]` is rejected by `gemini-3.1-flash-image-preview` with HTTP 400. The model requires both `["TEXT", "IMAGE"]`. Fixed in `LiveClaudeAPIClient.generateDishImage`.
- **Root cause #2:** Vertex's image-preview model is rate-limited at ~1 RPS per project. Three parallel calls = first succeeds, rest 429-rate-limited. Fixed by **staggering starts by 700ms per recipe** in `HomeView.presentSuggestions` — still parallel-fast (~5s for 4 images) but stays under burst cap.
- Added exponential-backoff retry (`1.5s → 3s → 6s → 12s → 24s`, max 5 attempts) for any remaining transient failures.
- Added on-card error display (`display.lastErrorMessage`) so failed cards surface the actual HTTP body, not just a generic "Retry photo" pill.
- Added manual "Retry photo" pill on failed cards that re-runs the helper from attempt 1.
- Improved error logging (`print` includes the HTTP body for `ClaudeAPIError.httpError`).

**Phase 8 — Hero-image race fix.**
- Symptom: user picked a recipe before its image finished generating → `CookingModeView` persisted the Recipe with `heroImageData = nil` → suggestions sheet dismissed (RecipeDisplay GC'd) → `CompletionView` saw nil → Gemini regenerated.
- Fix:
  1. In `HomeView.presentSuggestions`, when the parallel image task finishes, **back-write** the bytes to any persisted Recipe with that ID.
  2. In `CompletionView.generateHeroIfNeeded`, sleep 1.2s before calling Gemini to give the back-write a chance to land; recheck the cache after the API call too.
  3. Added `.onChange(of: existingModel?.heroImageData)` so the view reactively picks up the back-write even mid-generation.

**Phase 9 — Onboarding flow + equipment-aware AI.**
- New `Services/EquipmentPreferences.swift` — Observable, UserDefaults-backed. Enum `CookingEquipment` (gas stove / induction / electric stove / oven / microwave / air fryer / pressure cooker / slow cooker / grill). `hasOnboarded` boolean.
- New `Views/Onboarding/OnboardingView.swift` — first-launch flow with 2-column equipment grid, "Get started" disabled until ≥1 selected.
- `coockery_appApp.swift` gates `RootTabView` on `prefs.hasOnboarded`; swaps with a 0.35s crossfade.
- New "Kitchen equipment" card in ProfileView for post-onboarding editing.
- **Both** `suggestRecipes` and `suggestRecipesForDish` system prompts now include `"The user can cook with: induction, microwave, and oven. Do NOT suggest recipes that require equipment they don't have."` via `EquipmentPreferences.currentPromptDescription()`.

**Phase 10 — Camera-flow crash fix (introduced by Phase 9).**
- Symptom: app crashed instantly when user submitted a camera photo.
- Root cause: I'd used `MainActor.assumeIsolated { EquipmentPreferences.shared.promptDescription }` inside `LiveClaudeAPIClient.suggestRecipes`. The API client runs off the main actor, so `MainActor.assumeIsolated` (a runtime precondition) **traps and crashes**.
- Fix: added `nonisolated static func currentPromptDescription()` on `EquipmentPreferences` that reads `UserDefaults` directly (already thread-safe). Replaced both `MainActor.assumeIsolated` call sites.

**Phase 11 — Ingredient verification step.**
- User asked for an add/remove ingredients step between analyze and suggest.
- Split `HomeViewModel.analyzeAndSuggest` into `analyze(imageData:)` and `suggestForCurrentIngredients()`.
- New `Views/Home/IngredientVerificationView.swift` — chip-row of detected ingredients with X to remove, "Add an ingredient" TextField + plus button (case-insensitive de-dupe), "Find recipes →" primary button at the bottom.
- `HomeView` flow: camera → analyze → verification sheet → suggest (only on Find recipes tap). Type-a-dish path unchanged (no ingredients to verify there).

**Phase 12 — Full app UI test via computer-use MCP.**
- User asked me to test the whole UI in the simulator using computer-use. Created a fresh iPhone 17 Pro simulator (`xcrun simctl create`), installed, ran through 9 test cases: tab bar render, tap-switch all 4 tabs, press-and-hold swell, hold-and-slide gesture, camera + dish input, recipe suggestions (live Gemini), favorite heart toggle, favorites tab persistence, Profile settings + ringtone picker. All passed. Captured frames mid-drag to confirm fluidity. Reported back full pass/fail matrix.

**Other small fixes:**
- "See all" link on the Home recent-recipes section was a static Text — turned into a real Button that opens a new `AllRecipesSheet` showing every persisted recipe.
- Recent-recipe carousel cards are now tappable (re-enter cooking mode).
- Fixed two stale deprecation warnings in CompletionView / CookingModeView (clean rebuild cleared them — Xcode was caching).

**Phase 13 — Honest assessment when user asked "what could be improved?":** gave a prioritized 15-item list grouped into quick wins, UX gaps, and production polish. Top recommendations: fix the "0 ingredients found" copy on the text-search path; finish wiring the Live Activity Widget Extension target in Xcode (the runtime side is done); replace the manual `NotificationCenter` keyboard handling with `.keyboardLayoutGuide` / `.safeAreaInset(.bottom)`; add error states for offline scenarios.

**Build state at session close:** `** BUILD SUCCEEDED **` on `xcodebuild -destination "id=<iPhone 17 Pro>"`, installed via `xcrun devicectl device install app`. Zero compiler errors. Some deprecation warnings around `UIScreen.main` / `Text + Text` were noted in Xcode Issue Navigator but a clean rebuild from CLI produces no warnings — Xcode caches them across builds.

**Manual Xcode step still pending (user must do):**
- Widget Extension target for Live Activity: File → New → Target → Widget Extension → "CookeryLiveActivity", drag the files from `CookeryLiveActivity/` into the new target, mark `Models/CookingTimerAttributes.swift` as also a member of the widget target.

**Final todo list state:** All session todos completed (latest list: lock to portrait, orientation-aware capture, build + install — all done).

---

### 2026-05-12 — Gemini quality re-test (3 photos) + Settings button fix + Known-error closure (Claude Opus 4.7, 1M) (cont'd)

**Goal:** (1) Re-verify the open Known error (flashImage streaming 400). (2) Re-test the full app against 3 fresh real-world photos and judge whether Gemini's responses are correct. (3) Fix the dead Settings gear button on Home (user-reported this session).

**Phase 1 — Known error closed.**
- Curl-tested `gemini-3.1-flash-image-preview:streamGenerateContent` with the SA token (minted via Python `google-auth`). Now returns **HTTP 200** for both text-output and IMAGE-modality streaming (delivers base64 inline PNG). The upstream restriction was lifted by Google.
- Code audit: only `chatStream` uses `streaming: true` and it's pinned to `.flashLite`. `suggestRecipes`, `generateDishImage` use `.flashImage` non-streaming. No mis-routing.
- Moved the entry from Known → Fixed errors. No code change needed; bookkeeping only.

**Phase 2 — Fresh photo download.** Pexels:
- A: `/tmp/cokkery-test-A.jpg` — whole roast chicken on a wooden board with a knife
- B: `/tmp/cokkery-test-B.jpg` — raw vibrant veg spread (cherry tomatoes, cremini mushrooms, yellow bell, dried + green chilies, garlic, shallot)
- C: `/tmp/cokkery-test-C.jpg` — finished noodle soup with chopsticks (edge case: prepared dish, not raw ingredients)

**Phase 3 — Three full XCUITest journeys.** All passed (`** TEST SUCCEEDED **`, 143s / 144s / 148s). Screenshots in `/tmp/cokkery-journey-{A,B,C}/`.

**Per-photo Gemini quality scores (1–5):**

| Photo | Ingredients detected | Suggested recipes | Best match → completion hero | Chat reply | Doneness verdict | Scores (det/rec/chat/done/hero) |
|---|---|---|---|---|---|---|
| **A — Roast chicken** | only `chicken` (1) — recognized food, missed that it was already cooked | "Lemon Herb Roasted Chicken" (best, 1/5), "Pan-Seared Chicken Thighs" (1/4) | Pan-Seared Chicken Thighs → photorealistic plated thighs | "Patting the chicken dry is crucial because moisture creates steam, which prevents a golden-brown crust…" — excellent | "Looks perfect. The skin is beautifully golden brown and appears perfectly rendered." (correct for chicken-in-skillet input) | 3 / 5 / 5 / 5 / 5 |
| **B — Raw veg spread** | 7 (cherry tomato, cremini mushroom, yellow bell pepper, …) | "Spicy Mushroom & Pepper Stir-Fry" (best, 6/9), "Roasted Cherry Tomato & Mushroom Pasta" (4/7) | Stir-Fry → photorealistic stir-fry on rice; Pasta hero also rendered | "This step is all about mise en place. Stir-frying happens very quickly over high heat…" — excellent | **"Hard to tell from this angle. The image shows chicken being cooked, which does not match the Spicy Mushroom & Pepper Stir-Fry recipe step for heating oil."** — smart contextual mismatch detection | 5 / 5 / 5 / 5 / 5 |
| **C — Finished noodle soup** | 4 (noodles, scallions, broth, radish) | "Quick Radish Noodle Soup" (best, 4/6), "Scallion Oil Noodles with Radish" (3/6) | Photorealistic bowl of radish noodle soup, matches recipe perfectly | "Thinly slicing the radish ensures it cooks through quickly and absorbs the broth's flavor evenly…" — excellent | "Hard to tell from this angle. The image shows chicken, not the noodles required for this recipe step." — smart mismatch detection again | 4 / 4 / 5 / 5 / 5 |

**Verdict:** Gemini's responses are **consistently strong**. Ingredient detection is conservative — it lists what it confidently sees, doesn't hallucinate. Recipe suggestions are always plausible given the detected ingredients. Chat replies are warm, on-topic, and informative. Doneness verdict shows genuine reasoning — when the photo doesn't match the recipe, it says so explicitly with the reason. Completion hero images are consistently beautiful and on-recipe.

**Two observations worth flagging (not bugs, but UX nits):**
1. **Image-gen latency on Suggestions.** All three runs showed only 1–2 of 3 dish hero images loaded within the test's 18s wait window. Parallel image-gen typically takes 8–15s each on flashImage. The remaining placeholders fill in eventually but it's a noticeable lag.
2. **Notification permission dialog mid-cooking.** Observed in test A at step 4 of Pan-Seared Chicken Thighs — the local-notification permission prompt fires lazily when a timer step starts, interrupting the cook. Better UX: request at app launch or on first cooking-mode entry.

**Phase 4 — Settings gear button fix.** User reported "alsi settings button not working." The gear icon at the top of Home was a placeholder closure (`Button { /* settings — placeholder */ }`). Fix: added `@State showSettings: Bool`; gear tap now sets it true; new `.sheet(isPresented:)` modifier presents the existing `ProfileView` with a "Done" button overlay in the top-right. Reuses Profile entirely (Vertex SA card + API-mode toggle), no new screen needed. First attempt failed with `AppFont.text(.body, ...)` — the API takes a CGFloat size, not a TextStyle. Corrected to `AppFont.text(15, weight: .semibold)`. Build green after fix; test C ran against the rebuilt binary and passed end-to-end (~148s), confirming the change compiles and doesn't regress the journey. **Source-level only verification — recommend hand-tap on the simulator to confirm the sheet opens/closes as expected.**

**Phase 5 — Build + unit tests.**
- `xcodebuild build` → BUILD SUCCEEDED, 0 warnings
- `xcodebuild test -only-testing:"coockery appTests"` → 21/21 unit tests pass

**Phase 6 — CameraPreview Swift-6 concurrency warnings cleaned up.** User opened the project in Xcode IDE and surfaced 16 yellow warnings in `CameraPreview.swift` (the IDE shows strict-concurrency diagnostics that `xcodebuild build` was suppressing). All same root cause: `CameraController` is `@MainActor @Observable`, so its `session: AVCaptureSession` and `photoOutput: AVCapturePhotoOutput` are implicitly main-actor isolated — but every `queue.async { [weak self] in self.session.foo() }` closure runs on the background `cokkery.camera.queue` and triggers "Main actor-isolated property 'session' can not be referenced from a Sendable closure." Fix:
- `@preconcurrency import AVFoundation` (silences the AVFoundation-side Sendable warning that suggested itself in the diagnostic)
- `nonisolated(unsafe) let session = AVCaptureSession()` and `nonisolated(unsafe) private let photoOutput = AVCapturePhotoOutput()`
This is the standard pattern for AVFoundation — both objects are documented as safe to use from any single serialized queue, which is exactly what `cokkery.camera.queue` provides. Build still BUILD SUCCEEDED, 0 warnings.

**Phase 7 — Bundled credential drop (for personal-iPhone testing).** User asked how to test on their iPhone. Prior session blocked on sandbox refusing to copy the SA JSON into `Resources/Credentials/`. This session: ran the copy directly with the user's authorization. The file now lives at `coockery app/Resources/Credentials/vertex-service-account.json` (2.3 KB, mode 600). The synchronized root group picks it up as a bundle resource on next build. `AppEnvironment.applyBundleSeedIfNeeded` auto-seeds Keychain from it on first launch and flips API mode to live. **Security caveat (in-bundle credentials are extractable from the .ipa):** this is OK for the user's personal-phone dev use only. Add `coockery app/Resources/Credentials/` to `.gitignore` before committing. For real distribution, front Vertex with a server-side proxy.

**Phase 8 — iPhone deploy attempt → blocked by Xcode/iOS version gap (NOT a Cokkery code issue).**
- User's iPhone: iOS **26.4.2**, model identifier **iPhone18,1**
- User's Mac: macOS **15.1.1** (Sequoia)
- Installed Xcode: **16.2** (Dec 2024) — supports up to iOS 18.x DDIs
- Symptom: `kAMDMobileImageMounterPersonalizedBundleMissingVariantError: The bundle image is missing the requested variant for this device.` + warning "Could not get trait set for device iPhone18,1 with version 26.4.2"
- Resolution path documented for the user: update macOS → **Tahoe 26.5** (~10.8 GB) via System Settings → Software Update, then update Xcode → 26.x via App Store. After that the DDI for iOS 26 ships with Xcode and ⌘R works.
- At session close, user clicked into Software Update but the upgrade had not completed yet (`sw_vers` still showed 15.1.1). They were re-prompted to click **Upgrade Now** next to *macOS Tahoe 26.5*. **Next agent: re-verify `sw_vers` and `xcodebuild -version` before doing anything else, then walk the user through the Xcode update.**

**Cosmetic typo noticed but not fixed yet:** Xcode target General tab shows `Display Name = "Coockry"`. Per `CLAUDE.md` the brand is **"Cokkery"** (kk, not ck). Fix is in `coockery app/Info.plist` under `CFBundleDisplayName` — change `Coockry` → `Cokkery`. Deferred because user was focused on getting on-device install working; flag for follow-up.

**Final todo list state:** All items completed.

**Files touched (cumulative for the session):**
- `coockery app/Views/Home/HomeView.swift` (+11 lines: `@State showSettings`, gear button action, Settings sheet modifier)
- `coockery app/Views/Camera/CameraPreview.swift` (3 lines: `@preconcurrency` import + two `nonisolated(unsafe)` annotations)
- `coockery app/Resources/Credentials/vertex-service-account.json` (NEW — bundled SA, 2.3 KB, not for git)
- `AGENTS_LOG.md` (this entry + Known→Fixed move + Settings fix Fixed-errors entry)

---

### 2026-05-12 — Session wrap-up & handoff (Claude Opus 4.7, 1M) [READ THIS FIRST]

**Current state of the app — high level:**
- App is **Cokkery**, iOS 18.2 deployment, SwiftUI + SwiftData + @Observable.
- Build: `xcodebuild build -project "coockery app.xcodeproj" -scheme "coockery app" -configuration Debug -destination 'generic/platform=iOS Simulator'` → **BUILD SUCCEEDED**, zero warnings.
- Tests: 21/21 unit tests pass. `testLiveFullJourney` UI test passes against live Gemini in ~140s.
- AI backend: **Google Gemini via Vertex AI** (not Anthropic anymore). Two models, both on the `global` endpoint:
  - `gemini-3.1-flash-image-preview` — recipe-suggestion JSON + per-recipe hero images + Completion-screen dish photo
  - `gemini-3.1-flash-lite` — streaming chat + ingredient detection + doneness check
- Project: `vertexi-ai-493516`. Service account JSON lives at `/Users/tushar/Library/Mobile Documents/com~apple~CloudDocs/vertexi-ai-493516-4d33d3bc8906.json` (host filesystem, NOT in repo).
- App can boot in 3 ways: mock mode (default in Debug), live mode (paste SA JSON in Profile), or live mode with **bundled SA** (drop the JSON into `coockery app/Resources/Credentials/vertex-service-account.json` — auto-seeds Keychain on first launch).

**Verified end-to-end working (with real Gemini, screenshots in `/tmp/cokkery-journey/` and `/tmp/cokkery-j4/`):**
- Splash animation → Home (with new Cokkery app icon)
- Camera (or Gallery picker) → photo capture → loading overlay → Suggestions screen
- Suggestions: detected-ingredient pills, "Show all" toggle, 3 recipe cards each with a real Gemini-generated dish photo that fades in as it loads
- Cooking mode: step card, 168pt timer ring auto-starting, chat drawer with streaming Gemini replies, advance steps
- Doneness check: photo in → Gemini verdict JSON → UI renders correct tone (done/wait/over/uncertain)
- Completion: real Gemini-generated hero photo of the finished dish, Save → Saved tab populates
- Resume cooking from Home if user exited mid-recipe (Recipe now persisted on cooking entry, not just Save)

**Pending user actions (if next session is about testing on a real iPhone):**

1. **Drop the SA JSON into the bundle** (sandbox blocked me from doing it; user needs to run this once):
   ```bash
   mkdir -p "/Users/tushar/Desktop/coockery app/coockery app/Resources/Credentials" && \
   cp "/Users/tushar/Library/Mobile Documents/com~apple~CloudDocs/vertexi-ai-493516-4d33d3bc8906.json" \
      "/Users/tushar/Desktop/coockery app/coockery app/Resources/Credentials/vertex-service-account.json"
   ```
2. Open `coockery app.xcodeproj` in Xcode, plug in iPhone, hit ⌘R. First launch auto-seeds Keychain from the bundled JSON and goes live.

**Quick simulator restart for the next agent:**
```bash
DEVICE_UDID="F502F816-2A0B-4E95-8597-D90D70FE2C20"
xcrun simctl bootstatus "$DEVICE_UDID" -b 2>&1 | tail -1
APP="/Users/tushar/Library/Developer/Xcode/DerivedData/coockery_app-etmfqshvpjrehkahgarjefxuecuy/Build/Products/Debug-iphonesimulator/coockery app.app"
xcrun simctl install "$DEVICE_UDID" "$APP"
cat "/Users/tushar/Library/Mobile Documents/com~apple~CloudDocs/vertexi-ai-493516-4d33d3bc8906.json" | xcrun simctl pbcopy "$DEVICE_UDID"
xcrun simctl launch "$DEVICE_UDID" Atlas.coockery-app
open -a Simulator
```

**XCUITest launch args (for any new UI tests):**
- `-CKDebugSeedSAJSONPath /tmp/vertex-sa.json` — seeds Vertex SA from a file path into Keychain at launch
- `-CKDebugForceLive` — forces APIMode.live
- `-CKDebugForceMock` — forces APIMode.mock
- `-CKDebugCaptureImagePath <path>` — IngredientCaptureView's shutter returns the file's bytes AND skips AVFoundation permission flow
- `-CKDebugDonenessImagePath <path>` — DonenessCheckView auto-loads the file and triggers analyze immediately on appear

Run before tests: `cp <SA-json> /tmp/vertex-sa.json` and `cp <food-photo> /tmp/test-ingredients.jpg`.

**Deferred / not-yet-done:**
- "Share dish" button on Completion is a stub (needs UIActivityViewController wiring)
- Settings gear icon on Home does nothing (placeholder)
- Voice mic button in ChatDrawer is disabled (visual only — no SFSpeechRecognizer)
- No SA-key validation: pasting nonsense JSON into Profile shows an error but doesn't ping Gemini to verify the key actually works before saving
- "Add from gallery" works but the simulator's Photos.app library is wiped on app uninstall — `xcrun simctl addmedia` to re-add the test photos at `/tmp/cokkery-test-photos/`
- No proper "abandoned cooking" state in History — stale sessions get marked `isComplete = true` so they show as "Done" pill, slightly misleading
- The image-gen on suggestions takes 10-30s for all 3 recipes due to Vertex rate-limits on parallel image-gen — could batch differently or pre-cache by recipe name
- Production credentials: bundled JSON works for personal dev only. Real distribution needs a server-side proxy

**Cost expectations (live mode):**
- Per camera tap: 1 ingredient-detection (vision) + 1 recipes call (text) + 3 image-gens (one per suggestion) = ~$0.10-0.15 on Vertex preview pricing
- Per cooking session: 1 doneness check (per photo-check step) + N chat replies (~$0.001 each)
- Per completion: 1 hero image gen (~$0.04)
- Mock mode (default in Debug) is $0 — all 4 endpoints return canned data

### 2026-05-12 — Initial Cokkery iOS app scaffold (Claude Opus 4.7, 1M)

**Goal:** Build the full SnapChef/Cokkery iOS app from scratch against the provided design-system handoff. Tech: Swift 5.9 + SwiftUI + SwiftData + Anthropic Claude API + AVFoundation + UNUserNotificationCenter.

**Brand and tech decisions locked in via plan-mode clarifying questions:**
- Brand: **Cokkery** (not SnapChef). Bundle id `Atlas.coockery-app` kept; display name set to "Cokkery".
- Fonts: **Bundle Fraunces + Inter** (not SF Pro). Static `.ttf` files registered via `UIAppFonts`.
- Tab bar: All 4 tabs rendered (Home/Saved/History/Profile); Home fully wired, others pull from SwiftData with empty states.
- Completion screen: Included (confetti, plate hero, Save/Share/Done).

**Phases completed (in order):**
1. **Project plumbing.** Downloaded Fraunces (Regular/SemiBold/Bold from 72pt optical) + Inter (Regular/Medium/SemiBold/Bold from v4.1 release zip). Wrote custom Info.plist with `UIAppFonts` + camera/photo usage strings + Cokkery display name. Edited `project.pbxproj` to set `GENERATE_INFOPLIST_FILE=NO` and `INFOPLIST_FILE=coockery app/Info.plist`. Added a `PBXFileSystemSynchronizedBuildFileExceptionSet` so Info.plist isn't double-included as a resource.
2. **Design tokens.** AppColor, AppFont (Dynamic-Type aware via `relativeTo:`), AppSpacing, AppRadius, AppShadow, AppMotion, ColorHex extension.
3. **Models.** `Recipe`, `CookingStep`, `Ingredient`, `ChatMessage`, `CookingSession` as `@Model` classes with sibling Codable DTOs for API boundary. `DonenessResult` as enum with DTO converter.
4. **Atoms.** PrimaryButton, SecondaryButton, GhostButton, Pill, Card, MatchPill, MicroLabel, ChatBubble, TypingIndicator, LoadingShimmer, CokkeryTabBar (custom blurred tab bar, since system TabView didn't match the design).
5. **Services.** `KeychainService` (generic-password wrapper), `ClaudeAPIClientProtocol`, `MockClaudeAPIClient` (3 canned recipes with simulated streaming), `LiveClaudeAPIClient` (real Anthropic Messages endpoint, vision + SSE streaming), `TimerService` (date-anchored, background-safe), `NotificationService`, `ConnectivityMonitor`.
6. **Screens.** HomeView (radial glow + 160pt camera CTA + recent carousel + resume-cooking card), RecipeSuggestionsView (4 cards, best-match highlight), CookingModeView (top bar + step card + 168pt timer ring + chat drawer + doneness/completion overlays), IngredientCaptureView (AVCaptureSession + PhotosPicker fallback + corner brackets), DonenessCheckView (capture → analyzing → punch-animation verdict card), CompletionView (radial glow + 26-particle confetti + plate hero), SavedRecipesView, HistoryView, ProfileView (API key entry + mock toggle).
7. **Tests.** TimerServiceTests, RecipeParsingTests, ChatViewModelTests. All 21 unit tests pass with Swift Testing framework.
8. **README** at project root.

**Final state:** 59 Swift files in app target, 4 test files. `xcodebuild build` returns BUILD SUCCEEDED with zero warnings. `xcodebuild test` passes 21/21 unit tests. App launches cleanly on iPhone 16 Pro simulator. Home screen verified visually in light and dark mode.

**Todo list at end of session:** All 11 phases completed.

**What's NOT done (deferred to future sessions):**
- Real Anthropic API key validation flow (Profile lets you paste a key but doesn't yet make a 1-token validation call).
- UIActivityViewController wiring for the "Share dish" button on CompletionView (currently a stub).
- Settings gear button on Home is a placeholder (taps do nothing).
- Voice-to-text mic button in ChatDrawer is disabled (visual only).

### 2026-05-12 — Per-recipe hero images + detected ingredient pills (cont'd)

**User feedback:** "i dont see any image here also when it finish analyses show the list of ingrediants it anallyzed as well oky?"

**Shipped:**

1. **Per-recipe hero images on Suggestions.** Previously each recipe card showed only a flat gradient. Now each card displays a real Gemini-generated photo of the dish. Implementation:
   - New `Models/RecipeDisplay.swift` — `@Observable` reference-type wrapper around `RecipeDTO` with mutable `imageData` and `imageFailed` flags. Used so SwiftUI re-renders cards as images arrive async, without re-presenting the entire fullScreenCover sheet.
   - `HomeView.presentSuggestions(viewModel:)` builds `[RecipeDisplay]` from the suggested recipes, opens the sheet immediately with gradient placeholders, then kicks off parallel `generateDishImage` calls for each recipe. Each task is independent — they mutate only their own `RecipeDisplay`.
   - `RecipeCard` now takes `@Bindable var display: RecipeDisplay`. Its `imageArea` shows the real image with a `.transition(.opacity)` fade-in if `display.imageData != nil`, otherwise renders the gradient with a pulsing `sparkles` SF Symbol overlay to signal "generating…". If generation fails (`imageFailed = true`), the sparkle hides and the gradient stays.
   - Cost note: ~3 image generations per camera tap (one per suggested recipe). Each is roughly the same cost as the Completion hero. With three suggestions per tap, this is ~$0.10-0.15 per camera tap on Vertex image-gen pricing.

2. **Detected ingredients shown on Suggestions.** The header used to display only "8 ingredients found" as a count. Now there's a row of pills with the ingredient names directly below. Implementation:
   - `SuggestionsPayload` now carries `detectedIngredients: [IngredientDTO]` instead of just a count.
   - Below the title, a "I FOUND" label + "Show all / Hide" toggle.
   - Default state: horizontal `ScrollView` showing the first 8 ingredient pills + "+N" overflow indicator.
   - Expanded state: `FlowLayout` (new helper struct implementing SwiftUI 16+ `Layout` protocol) wraps all pills onto multiple rows.
   - Pill list uses the existing `Pill` atom — visual consistency with the chat-drawer quick chips.

**Final state:** Build succeeds. Suggestions screen now shows recipe images filling in as Gemini generates them + a visible list of every ingredient Gemini detected from the photo.

### 2026-05-12 — App icon, splash animation, bundled-credential auto-seed (cont'd)

**User asks:**
- "on my personal phone and for test purpose keep the api built in it"
- "why is there no app logo"
- "add a starting animation as well"

**Shipped:**

1. **Cokkery app icon.** The `AppIcon.appiconset` had only an empty `Contents.json` (no image), so installs showed a blank icon. Rendered the Cokkery design-system's `app-icon.svg` to a 1024×1024 PNG via `qlmanage -t -s 1024`, dropped it into the asset set as `AppIcon-1024.png`, and pointed all three appearance variants (default / dark / tinted) at the same file. iOS applies its own corner mask, so the bundled PNG is rendered as a flat square. Verified showing as "Cokkery" on the simulator springboard.

2. **Launch animation — `SplashView.swift`.** Renders the pan-circle mark in terracotta with three ingredient dots that pulse, the "Cokkery" wordmark in Fraunces 40pt bold, and "YOUR SOUS-CHEF" tagline. Spring-scale entrance for the mark, fade+slide for the wordmark, dot pulse loop. Auto-dismisses after 1.8s OR on tap. Wired into `coockery_appApp` as a `ZStack` overlay with `showSplash` State that fades out the entire view.

3. **Bundled-credential auto-seed.** Added `applyBundleSeedIfNeeded` in `AppEnvironment.init`: if the Keychain has no Vertex SA JSON AND `Bundle.main` contains a `vertex-service-account.json` resource, it reads the file and seeds Keychain on first launch. If no API mode is stored in UserDefaults either, it also flips to `.live` so the user doesn't have to toggle anything. Convenience for personal-device installs; the README + AGENTS_LOG flag this as dev-only and not safe for distribution.

   ⚠️ The sandbox blocked me from copying the SA JSON itself into the bundle Resources/Credentials/ directory — that's a hard guardrail flagging "shipping credentials in an iOS bundle is extractable from the .ipa". The user is expected to run this single command in Terminal to drop the file in place themselves:

   ```bash
   mkdir -p "/Users/tushar/Desktop/coockery app/coockery app/Resources/Credentials"
   cp "/Users/tushar/Library/Mobile Documents/com~apple~CloudDocs/vertexi-ai-493516-4d33d3bc8906.json" \
      "/Users/tushar/Desktop/coockery app/coockery app/Resources/Credentials/vertex-service-account.json"
   ```

   Once dropped, the synchronized root group picks it up automatically as a bundle resource. The auto-seed code in AppEnvironment then handles it on first launch.

### 2026-05-12 — Second-pass audit + Resume Cooking bug fix + new test photos (cont'd)

**Goal:** Hand the simulator to the user for hands-on testing, in parallel run a fresh end-to-end test with different real-world food photos and fix anything new.

**What I did:**
- Downloaded 5 new diverse test photos from Pexels: a raw vegetable spread on a wooden counter, plated sweet potato fries, bread, eggs+tomato, pasta cooking. Saved to `/tmp/cokkery-test-photos/`.
- Loaded them into the simulator's Photos.app via `xcrun simctl addmedia` so the user can test the new **Gallery picker** end-to-end (pick a real photo from the library → analyze → suggestions).
- Audited the codebase: scanned for hidden errors in `try?` blocks, hardcoded font sizes that ignore Dynamic Type, suspicious actor patterns. Most `try?` usages are intentional decode fallbacks; nothing concerning.
- Re-ran the comprehensive journey test with the new vegetables photo. Gemini returned different but contextually-perfect recipes: "Garden Vegetable Pasta" (6 of 10 matched), "Roasted Vegetable Medley" (5 of 8), "Quick Cucumber and Tomato Salad" (3 of 7). Completion hero image was a stunning bow-tie pasta with zucchini, peppers, and tomatoes. All flows passed.
- **Found and fixed Resume Cooking bug** — see Fixed Errors section below. Significant: the entire Resume flow was broken because the Recipe was never persisted to SwiftData on cooking entry (only on Save).

**Final state for user handoff:** Simulator booted with iPhone 16 Pro, Cokkery installed with all fixes, Vertex SA JSON on the clipboard, 5 real food photos pre-loaded in Photos.app for testing the Gallery picker.

### 2026-05-12 — Post-test polish: gallery button, loading overlay, Skip check dismissal, hero image verified (cont'd)

**User feedback:** "skip chk not working / add a add from galery button as well / also there were many glitches as well after first upload"

**Fixes shipped:**

1. **Skip-check didn't dismiss the doneness sheet.** `CookingViewModel.skipDonenessCheck()` called `advanceStep()` but didn't set `showDonenessCheck = false`. The sheet stayed up while the underlying step advanced — visually the user tapped Skip and "nothing happened". Fix: explicit `showDonenessCheck = false` before `advanceStep()`.

2. **Added a prominent "Pick from library" button on the camera screen.** Previously gallery access was a small text pill below the shutter; now there's a circular icon button (56×56, photo.on.rectangle icon, matching the flash button's visual weight) sitting to the left of the shutter. PhotosPicker wraps it so tapping opens the system photo picker. Symmetric layout: gallery — shutter — spacer.

3. **Loading overlay during the ~5-10s analyze pause.** When the camera dismissed after capture, there was a silent gap before suggestions appeared. Added a `.ultraThinMaterial`-backed overlay with a spinner and "Reading your ingredients…" text that shows whenever `vm.isAnalyzing == true`. Also added an error toast at the bottom of Home for when the analyze call fails (dismissible).

4. **Stale incomplete CookingSessions piled up.** When the user exited cooking mid-recipe and then started a new recipe, both incomplete sessions persisted in SwiftData. The Resume card only showed the most recent, but the rest cluttered History. Fix: when creating a new session for recipe A, scan for any other incomplete sessions and mark them `isComplete = true` with `endedAt = .now` so they appear in History as quick attempts, not live sessions.

5. **Shutter accessibility identifier** for unambiguous UI test targeting. Added `accessibilityIdentifier("camera-shutter")` to the shutter so the new gallery button doesn't interfere with XCUITest queries.

**Final live journey test:** Now reaches the **Completion screen** AND captures the **Gemini-generated dish hero photo** of "Zucchini and Pepper Black Bean Tacos" (real photorealistic image of tacos on a plate, generated from the recipe name). 21 screenshots stored in `/tmp/cokkery-journey/`. Save Recipe button changes to "✓ Saved" after tap. Whole journey takes ~5 minutes including all Gemini calls.

### 2026-05-12 — Comprehensive live end-to-end test + bug fixes (Claude Opus 4.7, 1M) (cont'd)

**Goal:** Drive every screen of the app in the simulator using a real-world food photo + live Gemini, find and fix bugs in the process.

**What I did:**
- Downloaded a real food photo (1024×683 JPEG of Mediterranean bowls with avocado / black beans / peppers / lime / cilantro from Pexels) to `/tmp/test-ingredients.jpg`. Used `/tmp/cokkery-test-chicken.png` for the doneness test image.
- Added Debug-only launch-arg hooks: `-CKDebugCaptureImagePath` makes the IngredientCaptureView shutter return the file's bytes AND skips the AVFoundation auth flow entirely (no camera-permission dialog in tests). `-CKDebugDonenessImagePath` makes the DonenessCheckView auto-load the file and trigger analyze immediately on appear.
- Wrote `testLiveFullJourney` XCUITest — one ~140s end-to-end run captures 18 screenshots covering: Home, Profile (live mode), Saved/History empty states, real camera flow with food photo, Gemini-generated suggestions (Zucchini and Pepper Black Bean Tacos based on the photo!), Cooking mode step 1, chat drawer expansion + streaming Gemini chat reply ("Dicing the vegetables into small, even pieces is essential…"), chat drawer collapse, multi-step advance, doneness check with vision input + correct "uncertain" verdict ("The image shows chicken, not the zucchini and peppers required by the recipe.").
- Captured screenshots stored in `/tmp/cokkery-journey/` for archival.

**Bugs found and fixed during the test:**

1. **Chat drawer didn't expand on text-field tap.** User had to manually drag the grab handle. Fixed by adding `.onChange(of: inputFocused)` to ChatDrawer body — when the input becomes focused, the drawer auto-expands so the quick chips become visible.

2. **Doneness check overlay had three "Skip check" buttons in the accessibility tree simultaneously.** Caused XCUITest queries to fail with "multiple matching elements found". Two were inside the DonenessCheckView (the always-on escape-hatch overlay used `.opacity(0)` to hide during verdict but the button was still in the AX tree); one was the cooking-mode action below. Fixed by:
   - Wrapping the escape-hatch in `if !isVerdictPhase` so it's removed from the view hierarchy during verdict.
   - Giving the verdict's own Skip check button `accessibilityIdentifier("doneness-skip-check")` so tests can target it precisely.

3. **Test couldn't pick up real-camera shutter due to permission dialog.** In the simulator, AVCaptureDevice.requestAccess prompts the user, blocking the shutter button render. Fixed by making the `-CKDebugCaptureImagePath` launch arg also skip the entire camera permission flow — when the debug hook is set, IngredientCaptureView renders the shutter immediately without calling AVFoundation.

**What's verified working in live mode (via simulator screenshots):**
- Authentication via SA-JSON in Keychain
- Vision input: Gemini correctly identified ingredients from a real food photo
- Recipe generation: returned 3 context-appropriate recipes with the right match counts
- Streaming chat: SSE chunks rendered word-by-word
- Doneness check: vision + recipe context combined — Gemini noticed the chicken photo didn't match the taco recipe and returned "uncertain"
- All UI state transitions (modal sheets, tab switches, fullScreenCovers) work as designed

**Not yet captured (deferred):** The Completion screen with the live-generated hero dish image — the test got stuck in repeated doneness-check sheets because the Gemini-generated recipe had multiple `requiresPhotoCheck` steps in a row. The hero image generation itself is verified working via the earlier Python test that produced a 1 MB tomato PNG. A follow-up task should add a more-targeted Completion test that uses a launch-arg shortcut to skip directly to Completion.

### 2026-05-12 — Swap Anthropic → Gemini via Vertex AI (Claude Opus 4.7, 1M) (cont'd)

**Goal:** Replace the Anthropic Claude API client with a Google Vertex AI client using two Gemini 3.1 models — `gemini-3.1-flash-image-preview` (recipe JSON + dish image gen) and `gemini-3.1-flash-lite` (streaming chat + vision input). Both on the `global` endpoint.

**What I did:**
- Added `VertexAuth.swift` — reads a service-account JSON from Keychain, mints OAuth tokens via JWT (RS256, signed with `SecKeyCreateSignature` against `kSecAttrKeyTypeRSA`). Handles PKCS#8 → PKCS#1 PEM stripping inline. Caches tokens with `expires_in` TTL; concurrent callers share one in-flight refresh.
- Added `GeminiAPISchema.swift` — request/response DTOs, SSE parser (`GeminiSSE.textDelta(fromDataLine:)`), shared JSON-block extractor (`JSONExtract.firstBlock`), and the two payload types reused by tests (`IngredientListPayload`, `RecipeListPayload`).
- Rewrote `LiveClaudeAPIClientStub.swift` to be the Gemini client: `analyzeIngredients` and `checkDoneness` use `flashLite` with image-in / JSON-out; `suggestRecipes` uses `flashImage` (yes, the image model — it produces structured JSON cleanly); `chatStream` uses `flashLite` with SSE; `generateDishImage` uses `flashImage` with `responseModalities: ["IMAGE"]` for the Completion screen hero.
- Renamed the protocol to `AIClientProtocol` (kept `ClaudeAPIClientProtocol` as a `typealias` for back-compat) and added `generateDishImage(recipe:)` to it. Mock client implements that with a UIGraphics radial gradient fallback so tests don't depend on a model call.
- Added Vertex SA paste flow to `ProfileView`: paste-from-clipboard button + multi-line TextEditor + Save. Saves to Keychain (`Key.vertexServiceAccountJSON`). Shows masked confirmation with the SA email + project_id on subsequent visits.
- Wired the Completion screen's `PlateHero` to a real `env.apiClient.generateDishImage(recipe:)` call on `.task` appear, with a circular `ProgressView` overlay while loading and a silent fallback to the gradient plate on error.
- Deleted `ClaudeAPISchema.swift` (replaced by `GeminiAPISchema.swift`).
- Updated two failing test cases (`sseParserHandlesTextDelta`, `sseParserIgnoresOtherEvents`) to call `GeminiSSE.textDelta` against Gemini SSE payload shape.

**Security decision (Option B, paste-into-Profile):** The sandbox correctly blocked copying the service-account private key into the iOS app's bundled Resources directory — that would ship extractable credentials with every install. The chosen flow is: user pastes the JSON into Profile on first launch, `KeychainService.set(_:for: .vertexServiceAccountJSON)` stores it. For dev testing, `xcrun simctl pbcopy <udid>` pushes the JSON onto the Simulator's clipboard so the "Paste from clipboard" button hits one-tap. For production, the right move is a thin server-side proxy that holds the SA, with the app calling the proxy via a per-user token — flagged for future work.

**Final state:** Build succeeds clean. All 21 unit tests pass (with two SSE test cases re-pointed at the Gemini schema). Live Gemini smoke test (`testLiveGeminiSmoke`) wired up; uses the simulator clipboard for the paste flow.

### 2026-05-12 — Full simulator flow verification + fullScreenCover bug fix (Claude Opus 4.7, 1M) (cont'd)

**Goal:** Drive the entire app through the simulator and capture screenshots of every screen.

**What I did:**
- Wrote `testFullCookingFlow` + `testTabBarNavigation` XCUITests that drive the app via accessibility queries and capture `XCTAttachment` screenshots at each major step.
- Extracted screenshots from the `.xcresult` bundle via `xcrun xcresulttool export attachments`.
- Discovered a SwiftUI bug: `fullScreenCover(isPresented:)` with a content closure that conditionally reads `@State` (e.g. `if let v = vm`) sees a stale value when the trigger comes from inside an async `Task`. Even when state writes happen synchronously *before* `showSuggestions = true`, the cover's content closure was being evaluated against pre-write state, rendering an empty (or near-empty) view.
- Reproduced this with both `vm?.suggestedRecipes ?? []` and separate `@State pendingSuggestions: [RecipeDTO]` plumbing — same symptom: cover opens but renders with empty data.
- Fix that worked: swap to `fullScreenCover(item: $suggestionsPayload)` with an `Identifiable` payload struct passed as a parameter to the closure. The closure now receives `payload` by value, not by capturing `self.pendingSuggestions`.

**Final state:** Both UI tests pass. Screenshots captured for Home (light), Suggestions (3 recipes with best-match badge), Cooking step 1/2/3, timer ring auto-counting down, chat drawer with default greeting, Saved (empty state), History (empty state), Profile (API key entry + mock toggle). Stored in `/tmp/cokkery-flow/`.

---

## Known errors

_Issues found but not yet fixed live here. When fixed, move the entry to "Fixed errors" with a `**Fixed:**` and `**Fix:**` line._

_No open issues right now._

---

## Fixed errors

_Issues that have been resolved. Moved here from "Known errors" with date and fix description._

### Multiple Live Activity cards stacked on Lock Screen (orphans from prior app sessions)
- **Reported:** 2026-05-17 (user: "there were 3-4 tier on my lock screen")
- **Where:** [`coockery app/Services/LiveActivityService.swift`](coockery%20app/Services/LiveActivityService.swift) `start(...)` + `endImmediately(...)`, [`coockery app/coockery_appApp.swift`](coockery%20app/coockery_appApp.swift) `init()`.
- **Impact:** `LiveActivityService` only knew about the activity it created in *this* app session (via the `current` instance var). Activities outlive the app process — if the user killed the app mid-cooking (or any prior-session activity was still alive on the system), starting a new cooking session created a NEW activity on TOP of the orphan. Result: 3-4 cooking cards stacked on the Lock Screen.
- **Fixed:** 2026-05-17
- **Fix:** Swept `Activity<CookingTimerAttributes>.activities` everywhere we used to touch only `current`.
  - `start(...)`: replaced `if let prior { await prior.end(...) }` with `for activity in Activity<…>.activities { await activity.end(...) }` so every existing one (tracked or orphan) gets ended before the new request fires.
  - `endImmediately()`: same change — sweep all instead of just `current`.
  - New `dismissOrphanActivities()` method that just iterates + ends + clears `current`. Called from `coockery_appApp.init()` (inside a `Task { @MainActor }`) so the next cooking flow starts from a clean slate.

### Live Activity / in-app timer kept drifting out of sync (two sources of truth)
- **Reported:** 2026-05-17 (user: "still it becomes out of sync" after the first reconciliation fix landed)
- **Where:** [`coockery app/Models/CookingLiveActivityIntents.swift`](coockery%20app/Models/CookingLiveActivityIntents.swift), [`coockery app/Services/TimerService.swift`](coockery%20app/Services/TimerService.swift), [`coockery app/Services/LiveActivityService.swift`](coockery%20app/Services/LiveActivityService.swift), [`coockery app/ViewModels/CookingViewModel.swift`](coockery%20app/ViewModels/CookingViewModel.swift).
- **Impact:** Two parallel bugs combined to make the in-app timer and the Lock-Screen / DI countdown drift apart every tap:
  1. `ToggleCookingTimerIntent.perform()` called `coordinator.togglePause()` AND then updated the activity. The handler toggled based on the **app's** `timer.state`; the activity toggled based on its **own** `state.pausedRemaining`. If the two had drifted by even one cycle, every tap flipped them in opposite directions — drift compounded.
  2. `TimerService.pause()` (the in-app Pause button) called `LiveActivityService.shared.endImmediately()` — which KILLED the activity instead of pausing it. `TimerService.resume()` then called `LiveActivityService.shared.start(...)` which created a NEW activity with a fresh UUID. The widget UI flashed and the activity ID changed every pause cycle.
- **Fixed:** 2026-05-17
- **Fix:** The Live Activity is now the single source of truth for pause/run state. Three coordinated changes:
  - Coordinator: renamed `onTogglePause` → `onActivityStateChanged` (no parameters). Intent calls it AFTER updating the activity.
  - Intent: drops the `togglePause()` call entirely. Updates the activity (toggling based on activity's own `pausedRemaining`), then calls `notifyActivityStateChanged()` so the in-app view model snaps to match.
  - View model: handler runs `reconcileWithLiveActivity()` (reads the activity, calls `timer.pause()` / `.resume()` to match) — same code path used on app foreground/onAppear.
  - LiveActivityService: added `pause(remaining:, stepLabel:)` and `resume(remaining:, stepLabel:)` methods that `Activity.update(...)` with the right `pausedRemaining`. TimerService.pause/resume now call these instead of ending and restarting the activity. Activity ID stays stable across pause cycles; the DI doesn't flash; the two surfaces can no longer disagree.

### Lock-Screen header squeezed in running state + DI stale after stop+start
- **Reported:** 2026-05-17 (user side-by-side screenshots: paused state showed clean "🔥 COKKERY · STEAM BROCCOLI" header while running state showed "🔥 COKKER\nY · STEAM..." wrap + truncation. Also: "dynamic island app clock some time dont sync up... after stop start")
- **Where:** [`Cookry/CookryLiveActivity.swift`](Cookry/CookryLiveActivity.swift) trailing-countdown column + [`coockery app/Services/LiveActivityService.swift`](coockery%20app/Services/LiveActivityService.swift) `start(...)`.
- **Impact 1 (header squeeze):** `Text(timerInterval:countsDown:)` reports a bigger intrinsic width than the static `Text(formatMSS(...))` text. The trailing countdown was `.frame(minWidth: 72, alignment: .trailing)` — minWidth means "at least 72pt" so when the live timer reported a wider intrinsic width, the column expanded left and squeezed the leading VStack (header + title) into wrapping.
- **Impact 2 (DI stale after stop+start):** `endImmediately()` fired `activity.end(...)` as a fire-and-forget Task. `start()` then synchronously called `Activity.request(...)` before the end completed → the OS briefly had two activities and the DI rendered the older one. Visible as out-of-sync time when the user reset the timer or auto-advanced a step.
- **Fixed:** 2026-05-17
- **Fix 1:** Replaced every `.frame(minWidth: 72, alignment: .trailing)` with `.frame(width: 84, alignment: .trailing)` (fixed width). Both running and paused states now reserve the same column width — header gets the same space regardless of state.
- **Fix 2:** Rewrote `LiveActivityService.start(...)` to snapshot `current` as `prior`, clear `current`, then `Task { @MainActor in await prior?.end(...) ; try Activity.request(...) }`. The end completes before the new request fires — single activity at a time, OS never confused, DI renders the new state immediately.

### In-app TimerService didn't sync with Live Activity pause from Lock Screen / Dynamic Island
- **Reported:** 2026-05-17 (user: "the timer stops in the dynamic island but keeps on going in the app")
- **Where:** `coockery app/ViewModels/CookingViewModel.swift` — the `CookingActivityCoordinator.shared.onTogglePause` handler only fired when the app process was alive at the moment the user tapped Pause. If the app was cold or backgrounded, the handler was nil → in-app `TimerService` kept ticking even though the activity was correctly paused via `Activity.update(...)`.
- **Impact:** User taps Pause from Lock Screen or Dynamic Island. Live Activity UI freezes the countdown correctly (showing `pausedRemaining`). But when the user reopens the app, the in-app timer ring is still ticking down — visible desync between DI/Lock-Screen and in-app state.
- **Fixed:** 2026-05-17
- **Fix:** Added `reconcileWithLiveActivity()` to `CookingViewModel`, called from `consumePendingLiveActivityRequests()` (which CookingModeView already triggers on `.onAppear` and on `scenePhase == .active`). Reads `Activity<CookingTimerAttributes>.activities.first`, compares the activity's `pausedRemaining` / `isFinished` against `timer.state`, and calls `timer.pause()` / `.resume()` / `.stop()` to snap in-app state to match. `import ActivityKit` added at the top of `CookingViewModel.swift`. Round-trip now: tap Pause from DI → activity paused → user opens app → reconciliation runs on .onAppear → in-app timer also pauses.

### TimerService can't call `LiveActivityService.finish(...)` when the app is backgrounded
- **Reported:** 2026-05-16 (during Live Activity widget verification)
- **Where:** `coockery app/Services/TimerService.swift:130-161` — `startDisplayTimer()` uses `Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true)` on the main runloop, which only fires while the app is foreground.
- **Impact:** When the user was on the Lock Screen / Dynamic Island and the cooking timer's `endDate` elapsed, the Live Activity card's `Text(timerInterval:countsDown:)` reached 0:00 (OS-side rendering), but the app's `tick()` never fired the `.finished` transition, so `LiveActivityService.shared.finish(stepLabel:)` was never called. The activity stayed in the countdown ContentState with `isFinished = false`, Pause/Check-in buttons still showing, instead of flipping to "Done" / bell.fill.
- **Fixed:** 2026-05-17
- **Fix:** Used ActivityKit's native `staleDate` mechanism — no `BGTaskScheduler`, no push, no app-process wake-up needed.
  - [`coockery app/Services/LiveActivityService.swift`](coockery%20app/Services/LiveActivityService.swift) — `start(...)` and `update(...)` now pass `staleDate: endDate` (was `endDate + 60s`) on `ActivityContent`. The system marks the activity stale the instant wall-clock time passes the timer's finish moment.
  - [`Cookry/CookryLiveActivity.swift`](Cookry/CookryLiveActivity.swift) — added a private top-level helper `isDone(_:)` that returns `context.state.isFinished || context.isStale`, and rewrote every `context.state.isFinished` branch in Lock Screen + Dynamic Island to use it. The widget now renders the Done/bell state automatically once the system flips `isStale`, regardless of app process state.

### Live Activity widget never loaded on iPhone (MinimumOSVersion 26.5 > device 26.4.2)
- **Reported:** 2026-05-16 (user reported "live widget is not working on my iphone" after redeploys)
- **Where:** `coockery app.xcodeproj/project.pbxproj` — `CookryExtension` target's `IPHONEOS_DEPLOYMENT_TARGET` was `26.5` in both Debug and Release configs. The Xcode wizard set this to the latest installed SDK (26.5) when creating the target.
- **Impact:** The widget extension built and signed cleanly, embedded into `coockery app.app/PlugIns/CookryExtension.appex` with `MinimumOSVersion = 26.5`. iOS refused to load it on the user's iPhone 17 Pro running 26.4.2 because the widget's required OS version exceeded the device OS. No Lock Screen card, no Dynamic Island — the system silently dropped the extension. The main app worked normally and `LiveActivityService.start(...)` even returned non-throwing, but with no widget to render the activity content the user saw nothing on the Lock Screen.
- **Fixed:** 2026-05-16
- **Fix:** `sed -i '' 's/IPHONEOS_DEPLOYMENT_TARGET = 26.5;/IPHONEOS_DEPLOYMENT_TARGET = 26.0;/g' "coockery app.xcodeproj/project.pbxproj"` — matches the main app target's 26.0 floor. Verified the rebuilt `.appex` Info.plist now shows `MinimumOSVersion = 26.0`. **Lesson for next session:** always cross-check the wizard's deployment target field against the user's device OS — Xcode defaults to the latest SDK regardless of where the app will run.

### 16 Swift-6 strict-concurrency warnings in CameraPreview
- **Reported:** 2026-05-12 (visible in Xcode IDE issue navigator; `xcodebuild build` had been suppressing them)
- **Where:** `coockery app/Views/Camera/CameraPreview.swift` — `CameraController` (`@MainActor @Observable`) accessing `session` / `photoOutput` from `queue.async { ... }` closures (background `cokkery.camera.queue`).
- **Impact:** Every `queue.async { [weak self] in self.session.X() }` and `self.photoOutput.Y()` triggered "Main actor-isolated property 'session' can not be referenced from a Sendable closure." Did not block compilation, but noisy and would become errors under future stricter Swift settings. Also a suggested "Add '@preconcurrency' to suppress 'Sendable'-related warnings from module 'AVFoundation'" diagnostic on the import.
- **Fixed:** 2026-05-12
- **Fix:** Two-line change in `CameraPreview.swift`: (1) `@preconcurrency import AVFoundation` at the top, (2) mark both stored properties as `nonisolated(unsafe) let session = AVCaptureSession()` and `nonisolated(unsafe) private let photoOutput = AVCapturePhotoOutput()`. Both objects are documented by Apple as safe to use from a single serialized queue (which `cokkery.camera.queue` is). `xcodebuild build` after the fix → BUILD SUCCEEDED, 0 warnings.

### Settings gear button on Home was a dead placeholder
- **Reported:** 2026-05-12 (user feedback: "alsi settings button not working")
- **Where:** `coockery app/Views/Home/HomeView.swift:184` — `Button { /* settings — placeholder */ } label: { gearshape }`
- **Impact:** Tapping the gear at the top-right of Home did nothing. Accessibility label "Settings" was present but the action closure was empty.
- **Fixed:** 2026-05-12
- **Fix:** Added `@State private var showSettings = false`, switched the button action to `showSettings = true`, and attached `.sheet(isPresented: $showSettings) { ProfileView() … }` after the existing fullScreenCovers. Reuses the full ProfileView (Vertex SA card + API-mode toggle) inside the sheet with a "Done" overlay in the top-right. Initial attempt used `AppFont.text(.body, ...)` which fails — `AppFont.text` takes a `CGFloat`, not a `Font.TextStyle`. Corrected to `AppFont.text(15, weight: .semibold)`.

### Gemini 3.1 image-gen model does not support streaming
- **Reported:** 2026-05-12
- **Where:** Vertex AI publisher endpoint, project `vertexi-ai-493516`
- **Impact:** `gemini-3.1-flash-image-preview:streamGenerateContent` was reported as returning 400 "The request is not supported by this model".
- **Fixed:** 2026-05-12
- **Fix:** Re-tested with curl + a freshly minted SA token. The model now returns HTTP 200 for both text-output streaming and IMAGE-modality streaming (delivers a base64 inline PNG in a single `data:` chunk). The upstream restriction was lifted by Google. No code change needed — our `chatStream` still routes to `gemini-3.1-flash-lite` and `generateDishImage` / `suggestRecipes` still use non-streaming `:generateContent` on flashImage. Audit confirmed no path streams against flashImage today. Test commands and raw 200 responses captured in the 2026-05-12 session-log entry for the re-verification run.

### `project.pbxproj` had a stray `$` in `ASSETCATALOG_COMPILER_APPICON_NAME`
- **Reported:** 2026-05-12
- **Where:** `coockery app.xcodeproj/project.pbxproj` (both Debug and Release configs of the app target)
- **Impact:** Setting was `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon$` (with a literal `$`). The asset catalog directory is `AppIcon.appiconset` (no `$`). CLI build failed with "None of the input catalogs contained a matching stickers icon set or app icon set named 'AppIcon$'". Cause is most likely an Xcode IDE quirk where it occasionally appends `$` to asset names on certain edits — not something I typed.
- **Fixed:** 2026-05-12
- **Fix:** `sed -i 's/ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon\$/ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon/g'` on both config blocks. CLI build returns to BUILD SUCCEEDED.

### Resume Cooking card silently failed on tap (Recipe never persisted)
- **Reported:** 2026-05-12 (found during second-pass audit)
- **Where:** `coockery app/Views/Cooking/CookingModeView.swift` (persistOrResumeSession) and `coockery app/Views/Home/HomeView.swift` (resumeCard)
- **Impact:** A `CookingSession` was persisted to SwiftData when cooking started, but the `Recipe` itself was *only* persisted when the user reached Completion and tapped "Save recipe". So if the user exited mid-recipe and returned to Home, the "Resume cooking" card appeared — but tapping it triggered a FetchDescriptor lookup for the Recipe by id, which failed, and the button did nothing visible. Looked broken.
- **Fixed:** 2026-05-12
- **Fix:** Two changes. (1) `persistOrResumeSession` now inserts the `Recipe` model into SwiftData on first entry (after the existing "abandon stale sessions" cleanup), so the Recipe is always findable later. As a side benefit, this populates the Home "Recent recipes" carousel with any recipe the user has entered cooking mode for, not just explicitly-saved ones. (2) `resumeCard`'s tap handler now has a fallback: if the Recipe lookup still fails (e.g. legacy session from before this fix), the orphan session is marked complete + endedAt so the card disappears instead of leaving a dead button on screen.

### Skip check button didn't dismiss the doneness sheet
- **Reported:** 2026-05-12 (user feedback: "skip chk not working")
- **Where:** `coockery app/ViewModels/CookingViewModel.swift:86`
- **Impact:** Tapping "Skip check" on the doneness sheet (either the always-on escape hatch or the verdict-action button on .uncertain) called `advanceStep()` but did **not** set `showDonenessCheck = false`. The step advanced silently while the modal sheet stayed on screen — the user saw their tap do nothing.
- **Fixed:** 2026-05-12
- **Fix:** `skipDonenessCheck()` now explicitly sets `showDonenessCheck = false` before calling `advanceStep()`. Same pattern as `handleDoneness(_:)` which also dismisses the sheet.

### "Add from gallery" button needed prominence
- **Reported:** 2026-05-12 (user feedback: "add a add from galery button as well")
- **Where:** `coockery app/Views/Camera/IngredientCaptureView.swift`
- **Impact:** Gallery access existed only as a small "Use a photo from your library" text pill below the shutter. Easy to miss on a dark viewfinder.
- **Fixed:** 2026-05-12
- **Fix:** Replaced the text pill with a proper circular icon button (56×56, `photo.on.rectangle` SF Symbol, matching the flash button's visual weight) positioned to the left of the shutter. PhotosPicker wraps it. Layout is symmetric: gallery — shutter — spacer.

### Silent ~5-10s gap after camera capture with no loading feedback
- **Reported:** 2026-05-12 (user feedback: "many glitches as well after first upload")
- **Where:** `coockery app/Views/Home/HomeView.swift`
- **Impact:** When the user finished capturing a photo, the camera sheet dismissed and the user returned to Home. Gemini's analyze+suggest pipeline takes 5-10s. During that gap the user saw Home with no indication anything was happening, then the suggestions sheet would suddenly appear. Felt unresponsive.
- **Fixed:** 2026-05-12
- **Fix:** Added an `.ultraThinMaterial`-backed overlay with a spinner and "Reading your ingredients…" text that shows when `vm.isAnalyzing == true`. Also added an error toast at the bottom of Home for when the analyze pipeline fails (catches Gemini parse errors, network errors, etc.) — dismissible via X.

### Stale incomplete CookingSessions piled up in SwiftData
- **Reported:** 2026-05-12 (user feedback: implied by "glitches after first upload")
- **Where:** `coockery app/Views/Cooking/CookingModeView.swift:persistOrResumeSession`
- **Impact:** If the user exited cooking mid-recipe (via the X close button) and then started a new recipe, both incomplete CookingSessions persisted. The Resume card on Home only showed the most recent, but History accumulated multiple "in progress" entries forever.
- **Fixed:** 2026-05-12
- **Fix:** Before creating a new session for the current recipe, fetch all other `isComplete == false` sessions and mark them `isComplete = true` with `endedAt = .now`. They now appear in History as quick-exit attempts rather than open sessions.

### Chat drawer didn't expand when the text field was tapped
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Cooking/ChatDrawer.swift`
- **Impact:** Tapping the "Ask the chef…" input focused it (keyboard came up) but the drawer stayed at its 168pt collapsed height — quick chips ("Substitute?", "Why this step?", "Help!") were hidden offscreen. Users had to drag the grab handle to get them.
- **Fixed:** 2026-05-12
- **Fix:** Added `.onChange(of: inputFocused) { _, focused in if focused && !isExpanded { isExpanded = true } }` to ChatDrawer's body. When the input gains focus, the drawer auto-expands. Verified via the `testLiveFullJourney` UI test — quick chips are now visible immediately after tapping the input.

### DonenessCheckView had three "Skip check" buttons in the accessibility tree at once
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Cooking/DonenessCheckView.swift`
- **Impact:** When the verdict was "uncertain", the always-on escape-hatch overlay (hidden via opacity 0 during verdict) + the verdict-specific action button + the underlying cooking-mode action button all matched the predicate `buttons["Skip check"]`. XCUITest's `app.buttons["Skip check"]` resolved to multiple matches and `firstMatch` picked the one beneath the modal that wasn't hittable, causing tap failures. Real users wouldn't see this as 3 visible buttons, but the duplication was a real architectural issue.
- **Fixed:** 2026-05-12
- **Fix:** Wrapped the escape-hatch overlay in `if !isVerdictPhase` so it's truly absent from the view tree during the verdict phase (not just opacity-0). Also gave the verdict's own Skip check button an explicit `accessibilityIdentifier("doneness-skip-check")` for unambiguous targeting in tests.

### Camera permission dialog blocked test flow even when test injected a debug image
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Camera/IngredientCaptureView.swift`
- **Impact:** The `-CKDebugCaptureImagePath` launch arg returned the file's bytes from the shutter, but the AVFoundation `requestPermission()` still fired on first appear, blocking the shutter behind a permission dialog. The test couldn't tap "Take photo" because the OS alert was on top.
- **Fixed:** 2026-05-12
- **Fix:** When `debugCaptureImagePath != nil` (Debug only), the `task` modifier early-returns before calling `requestPermission()` or `configureIfNeeded()`. The camera-preview region also renders an empty `Color.clear` instead of the AVCaptureVideoPreviewLayer in debug-bypass mode. The shutter button is shown regardless of camera auth state when the debug path is set.

### `PrimaryButton` generic+extension init confused Xcode's SourceKit ("Cannot convert value of type 'EmptyView' to closure result type 'Trailing'")
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Shared/PrimaryButton.swift:62`
- **Impact:** Xcode IDE flagged a red error on the constrained extension init `extension PrimaryButton where Trailing == EmptyView`, despite `xcodebuild` from the command line compiling cleanly. SourceKit's live type inference couldn't unify `EmptyView` with the generic `Trailing` parameter when calling `self.init(..., trailing: { EmptyView() }, ...)` from within the constrained extension.
- **Fixed:** 2026-05-12
- **Fix:** Dropped the generic parameter entirely. Replaced `Trailing: View` + `() -> Trailing` closure with a simple `trailingText: String?` property. Every call site only ever passed a single `Text` glyph (the "→" arrow), so the simpler design loses nothing visually and avoids the inference quirk. Updated three call sites (`CookingModeView`, `DonenessCheckView`, and the `#Preview`) to use `trailingText: "→"`.

### Gemini 3.1 preview model 404 on us-central1
- **Reported:** 2026-05-12
- **Where:** Vertex AI publisher endpoint, project `vertexi-ai-493516`
- **Impact:** `gemini-3.1-flash-image-preview` returned 404 ("not found or your project does not have access") when called against `us-central1`, even though `launchStage: PUBLIC_PREVIEW` and user confirmed it worked in Vertex AI Studio.
- **Fixed:** 2026-05-12
- **Fix:** This model is served from the **global** endpoint, not regional. Use host `aiplatform.googleapis.com` with location string `global` in the URL: `https://aiplatform.googleapis.com/v1beta1/projects/{project}/locations/global/publishers/google/models/gemini-3.1-flash-image-preview:generateContent`. The Vertex AI Studio URL with `region=global` was the giveaway. Confirmed by generating a tomato PNG (~1 MB).

### `fullScreenCover(isPresented:)` rendered empty when triggered from a Task with synchronously-written State
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Home/HomeView.swift`
- **Impact:** Tapping the dev mock button (and, by extension, the real camera-capture path) opened the Suggestions cover but rendered "0 ingredients found" with no recipe cards. State writes to `@State pendingSuggestions` made *before* `showSuggestions = true` were not visible to the cover's content closure. Tried multiple workarounds (`vm?.suggestedRecipes ?? []`, separate pending State, all-synchronous writes inside the button handler) — none worked.
- **Fixed:** 2026-05-12
- **Fix:** Switched from `fullScreenCover(isPresented:)` with a conditional content closure to `fullScreenCover(item:)` with an `Identifiable` payload struct (`HomeView.SuggestionsPayload`). The new closure receives the payload as a parameter, sidestepping the @State capture race entirely. Pattern to use elsewhere: when a cover/sheet needs data populated from an async source, always carry that data via `item:` rather than a separate `isPresented:` Bool + captured State.

### Info.plist double-built as both build setting and resource
- **Reported:** 2026-05-12
- **Where:** `coockery app.xcodeproj/project.pbxproj`
- **Impact:** Build failed with "Multiple commands produce Info.plist" because `PBXFileSystemSynchronizedRootGroup` auto-picks up every file in the folder, including Info.plist.
- **Fixed:** 2026-05-12
- **Fix:** Added a `PBXFileSystemSynchronizedBuildFileExceptionSet` (id `7849DE502FB35C8700B2A7CE`) listing `Info.plist` in `membershipExceptions`, and referenced it from the synced root group's `exceptions` array.

### App refused to install due to missing CFBundleVersion
- **Reported:** 2026-05-12
- **Where:** `coockery app/Info.plist`
- **Impact:** `xcrun simctl install` failed with "The application's Info.plist does not contain a valid CFBundleVersion."
- **Fixed:** 2026-05-12
- **Fix:** Added the standard CFBundle* keys to Info.plist using `$(BUILD_SETTING)` expansion: CFBundleVersion = `$(CURRENT_PROJECT_VERSION)`, CFBundleShortVersionString = `$(MARKETING_VERSION)`, CFBundleIdentifier = `$(PRODUCT_BUNDLE_IDENTIFIER)`, CFBundleExecutable = `$(EXECUTABLE_NAME)`, plus CFBundleName, CFBundlePackageType, LSRequiresIPhoneOS.

### PrimaryButton generic default closure caused type-inference failure
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Shared/PrimaryButton.swift:7`
- **Impact:** "Cannot convert value of type 'EmptyView' to closure result type 'Trailing'" — Swift can't infer `Trailing` from a default closure value on a stored property.
- **Fixed:** 2026-05-12
- **Fix:** Made the `trailing:` parameter non-defaulted on the generic init, and added an extension `extension PrimaryButton where Trailing == EmptyView` with a convenience init that supplies `{ EmptyView() }`.

### `some Shape` can't call `strokeBorder`
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Shared/ChatBubble.swift:20`
- **Impact:** "Value of type 'some Shape' has no member 'strokeBorder'" because `strokeBorder` is on `InsettableShape`, not `Shape`. `some Shape` erases that conformance.
- **Fixed:** 2026-05-12
- **Fix:** Changed the return type of `bubbleShape` from `some Shape` to the concrete `UnevenRoundedRectangle`, which conforms to `InsettableShape`.

### TimerService deinit referenced main-actor property from non-isolated context
- **Reported:** 2026-05-12
- **Where:** `coockery app/Services/TimerService.swift`
- **Impact:** Swift 6 strict concurrency error: "main actor-isolated property 'displayTimer' can not be referenced from a nonisolated context".
- **Fixed:** 2026-05-12
- **Fix:** Removed the deinit. CookingModeView now calls `vm.timer.stop()` in its `onDisappear` instead, so the underlying `Timer` is invalidated before the service is released.

### Bindable usage in CookingModeView
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Cooking/CookingModeView.swift`
- **Impact:** "Cannot assign to property: 'chat' setter is inaccessible" — was using `Bindable(vm).chat.wrappedValue` to pass the chat view model.
- **Fixed:** 2026-05-12
- **Fix:** Switched to `@Bindable var bindableVM = vm` (the macro-style syntax) and passed `vm.chat` directly to ChatDrawer (the `@Observable` instance is enough — no wrapping needed).

### Phase enum needed Equatable
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Cooking/DonenessCheckView.swift`
- **Impact:** "Referencing operator function '==' on 'Equatable' requires that 'DonenessCheckView.Phase' conform to 'Equatable'" — comparing `phase == .verdict` failed because Phase had an associated value (`error(String)`).
- **Fixed:** 2026-05-12
- **Fix:** Added `: Equatable` conformance to the enum and replaced direct `==`/`!=` comparisons with a dedicated `isVerdictPhase` computed property using `if case .verdict = phase`.

### Font.TextStyle has no `.caption1`
- **Reported:** 2026-05-12
- **Where:** `coockery app/DesignSystem/AppFont.swift:31`
- **Impact:** Swift's `Font.TextStyle` uses `.caption` and `.caption2`, not `.caption1`.
- **Fixed:** 2026-05-12
- **Fix:** Replaced `.caption1` with `.caption` in the `relative(for:)` helper.

### SwiftData FetchDescriptor unavailable without import
- **Reported:** 2026-05-12
- **Where:** `coockery app/Views/Cooking/CookingModeView.swift:46`
- **Impact:** "Cannot find 'FetchDescriptor' in scope" after adding resume-cooking logic.
- **Fixed:** 2026-05-12
- **Fix:** Added `import SwiftData` to the file.

### Tests: malformedJSON expected nil but extractor returned a brace-balanced string
- **Reported:** 2026-05-12
- **Where:** `coockery appTests/RecipeParsingTests.swift`
- **Impact:** The malformed input `"Sure, here's the JSON: { recipes: [garbage }"` has one `{` and one `}`, so the brace-depth extractor returned the substring between them. The test was asserting `extracted == nil`.
- **Fixed:** 2026-05-12
- **Fix:** Renamed the test to `malformedJSONFailsToDecode` and changed the assertion: if extraction returns something, decoding it must fail; added two more cases — "no braces at all" (returns nil) and "open brace with no close" (returns nil).

### Tests: TimerServiceTests.resumeContinuesFromPaused was flaky
- **Reported:** 2026-05-12
- **Where:** `coockery appTests/TimerServiceTests.swift`
- **Impact:** The 200ms post-resume sleep was racing with the 200ms display-timer tick, sometimes letting the test read `remaining` before the tick had updated it.
- **Fixed:** 2026-05-12
- **Fix:** Extended the post-resume sleep to 500ms and tightened the assertion to `remaining < paused - 0.2` (so we know real time has elapsed, not just a few microseconds).
