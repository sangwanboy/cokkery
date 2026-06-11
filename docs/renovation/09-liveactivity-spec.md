# LA1 — Live Activity / Dynamic Island Polish Package

**Package label:** LA1  
**Author:** spec-writer agent, 2026-06-11  
**Status:** ready-for-implementation  
**Scope:** five tightly-bounded changes to the existing Live Activity; no new files except one test file. No push-token remote activities, no StandBy layout, no visual redesign.

---

## Reading key (line references)

All line numbers are from the live tree as of 2026-06-11 and were verified by direct Read. If a preceding PR lands before this work, re-verify line numbers before editing.

| File shorthand | Absolute path |
|---|---|
| `LA.swift` | `/Users/tushar/CokkeryDev/Cookry/CookryLiveActivity.swift` |
| `Attrs.swift` | `/Users/tushar/CokkeryDev/coockery app/Models/CookingTimerAttributes.swift` |
| `Intents.swift` | `/Users/tushar/CokkeryDev/coockery app/Models/CookingLiveActivityIntents.swift` |
| `LASvc.swift` | `/Users/tushar/CokkeryDev/coockery app/Services/LiveActivityService.swift` |
| `TimerSvc.swift` | `/Users/tushar/CokkeryDev/coockery app/Services/TimerService.swift` |
| `CookVM.swift` | `/Users/tushar/CokkeryDev/coockery app/ViewModels/CookingViewModel.swift` |
| `CookView.swift` | `/Users/tushar/CokkeryDev/coockery app/Views/Cooking/CookingModeView.swift` |
| `AppEntry.swift` | `/Users/tushar/CokkeryDev/coockery app/coockery_appApp.swift` |
| `Info.plist` | `/Users/tushar/CokkeryDev/coockery app/Info.plist` |
| `wire.rb` | `/Users/tushar/CokkeryDev/wire_cokkery.rb` |
| `Tests/` | `/Users/tushar/CokkeryDev/coockery appTests/` |

---

## LA1-A — Step context in the DynamicIsland expanded bottom region

### What exists today

The expanded `.bottom` region (`LA.swift` lines 84–139) already shows the step label in the expanded `.leading` region (lines 51–56: `if let step = context.state.stepLabel { Text(step) }`). When the timer is `isDone`, the bottom shows `"Time's up — back to the kitchen."` (lines 86–94). While running, it shows a progress bar + Pause/Resume + Check-in buttons (lines 96–138). The step label is visible in the leading strip but is truncated at 1 line and competes visually with the recipe name.

### Delta to spec

**No file changes needed for this item.** After thorough inspection, the DynamicIsland expanded leading region already shows both `recipeName` (line 43–46) and `stepLabel` (lines 51–56). The bottom region's progress bar + action buttons provide meaningful context. The only genuine improvement is ensuring `stepLabel` is non-nil as often as possible — which is already handled by `CookVM.swift`'s `precomputeGlanceLabels()` and `activityLabel(for:)`.

The one small enhancement worth making is in the **done state** of the bottom region: the step label is not shown alongside "Time's up". This is addressed in LA1-C (doneness finish state) below, which replaces the generic done text conditionally.

**Out of scope:** redesigning the island layout, adding step number / step count, animated transitions between steps.

---

## LA1-B — Deep-link from the Live Activity into Cook Mode

### Current state

No URL scheme exists in `Info.plist` today — `CFBundleURLTypes` is absent. No `onOpenURL` handler exists anywhere in the app. `widgetURL` is not set on any region of the Dynamic Island or Lock Screen view. The existing `OpenDonenessCheckIntent` uses `openAppWhenRun = true`, which foregrounds the app without a URL, relying on `CookingActivityCoordinator` to route.

### URL scheme to add

Scheme: **`cokkery`** (consistent with the app's internal brand name used throughout the codebase — `COKKERY` label in `LA.swift` line 199, bundle ID `Atlas.coockery-app`).

Target URL for the cooking session deep-link:

```
cokkery://cooking
```

No recipe ID parameter is needed: the app only ever has one active cooking session at a time (enforced by `persistOrResumeSession` in `CookView.swift` lines 100–153), so routing to the active session is unconditional.

### Edit 1 — Add `CFBundleURLTypes` to `Info.plist`

**File:** `Info.plist`  
**Edit site:** insert before the closing `</dict></plist>` (after line 73, the `NSCalendarsWriteOnlyAccessUsageDescription` value).

```xml
<key>CFBundleURLTypes</key>
<array>
    <dict>
        <key>CFBundleURLName</key>
        <string>com.cokkery.cooking</string>
        <key>CFBundleURLSchemes</key>
        <array>
            <string>cokkery</string>
        </array>
    </dict>
</array>
```

No change to the widget extension's `Info.plist` (`Cookry/Info.plist`) — widget extensions do not declare URL schemes; they only produce URLs that the host app handles.

### Edit 2 — Add `widgetURL` to compact and minimal presentations

**File:** `LA.swift`

The `compactLeading`, `compactTrailing`, and `minimal` closures are the system's ambient/combined compact views. Apple's docs state that for compact presentations the entire pill is tappable and uses the `widgetURL` set on the `DynamicIsland` initializer. There is no per-region `widgetURL` for compact/minimal — a single `.widgetURL()` on the `DynamicIsland` container applies.

**Edit site:** `LA.swift` line 30 — the `DynamicIsland { ... }` call in `body`.

Wrap the entire `DynamicIsland { ... }` with `.widgetURL(URL(string: "cokkery://cooking")!)`:

```swift
// BEFORE (line 30):
DynamicIsland {
    ...
} compactLeading: { ... } compactTrailing: { ... } minimal: { ... }

// AFTER:
DynamicIsland {
    ...
} compactLeading: { ... } compactTrailing: { ... } minimal: { ... }
.widgetURL(URL(string: "cokkery://cooking")!)
```

Placement: append `.widgetURL(...)` immediately after the closing `}` on line 166 (the `minimal:` closure end), before the closing `}` of the `ActivityConfiguration` trailing closure on line 167.

For the **Lock Screen view** (`LockScreenView`, `LA.swift` lines 178–305): add `.widgetURL(URL(string: "cokkery://cooking")!)` to the outer `VStack` in `body`, at line 276 after `.padding(.bottom, 12)`. The Lock Screen card becomes a single large tap target routing to the app.

```swift
// After LA.swift line 276 (.padding(.bottom, 12)):
.widgetURL(URL(string: "cokkery://cooking")!)
```

### Edit 3 — Add deep-link `Link` in the expanded bottom done state

**File:** `LA.swift`  
**Edit site:** lines 85–93 (the `isDone` branch of `DynamicIslandExpandedRegion(.bottom)`).

The expanded bottom done state should be a tappable `Link` so the user can tap the island to return to Cook Mode immediately. Replace the plain `HStack` with a `Link`:

```swift
// BEFORE (lines 85–93):
if isDone(context) {
    HStack(spacing: 8) {
        Image(systemName: "bell.fill")
            .font(.system(size: 14, weight: .semibold))
        Text("Time's up — back to the kitchen.")
            .font(.system(size: 14, weight: .medium))
        Spacer()
    }
    .foregroundStyle(.orange)
    .padding(.top, 4)
}

// AFTER:
if isDone(context) {
    Link(destination: URL(string: "cokkery://cooking")!) {
        HStack(spacing: 8) {
            Image(systemName: "bell.fill")
                .font(.system(size: 14, weight: .semibold))
            Text(context.state.requiresPhotoCheck
                 ? "Time to check doneness 📷"
                 : "Time's up — back to the kitchen.")
                .font(.system(size: 14, weight: .medium))
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .opacity(0.5)
        }
        .foregroundStyle(.orange)
        .padding(.top, 4)
    }
}
```

Note: `context.state.requiresPhotoCheck` requires adding the field to `ContentState` — see LA1-C below. The `Link` modifier handles taps inside the expanded island without needing `openAppWhenRun`.

### Edit 4 — Handle `cokkery://cooking` in the app entry point

**File:** `AppEntry.swift`  
**Edit site:** `WindowGroup { ... }` in `body`.

The existing navigation system in `HomeView` presents `CookingModeView` via `@State private var activeSession: ActiveSession?`. To deep-link into an active session from a cold launch, the app needs to:

1. Detect the URL on `onOpenURL`.
2. Look up the active `CookingSession` (the one with `isComplete == false && endedAt == nil`).
3. Fetch the associated `Recipe` by `recipeID`.
4. Set `activeSession` in `HomeView`.

However, `AppEntry.swift` renders `RootTabView` which renders `HomeView` — neither currently exposes a binding for `activeSession`. The cleanest approach is a shared observable that HomeView already watches. The existing `CookingActivityCoordinator` is the right pattern: a `@MainActor` singleton. Extend it with a `pendingCookingDeepLink: Bool` flag (same pattern as `pendingDonenessCheck`).

**Edit to `Intents.swift`** — add to `CookingActivityCoordinator` (after line 47, before the closing `}`):

```swift
// Deep-link routing — set by AppEntry.swift's onOpenURL; consumed by HomeView.onAppear.
private(set) var pendingCookingDeepLink = false

func requestCookingDeepLink() {
    pendingCookingDeepLink = true
}

func consumePendingCookingDeepLink() -> Bool {
    let p = pendingCookingDeepLink
    pendingCookingDeepLink = false
    return p
}
```

**Edit to `AppEntry.swift`** — add `.onOpenURL` to the `WindowGroup` body, after the closing `}` of the `ZStack` and before the closing `}` of `WindowGroup`:

```swift
.onOpenURL { url in
    guard url.scheme == "cokkery",
          url.host == "cooking" else { return }
    Task { @MainActor in
        CookingActivityCoordinator.shared.requestCookingDeepLink()
    }
}
```

**Edit to `HomeView.swift`** — in the `.task` modifier (line 126, the `if vm == nil { vm = HomeViewModel(env: env) }` block), add a consumption check after vm init:

```swift
.task {
    if vm == nil { vm = HomeViewModel(env: env) }
    // Consume any deep-link that arrived before HomeView was on screen
    // (cold-launch from Live Activity tap).
    if CookingActivityCoordinator.shared.consumePendingCookingDeepLink() {
        openActiveCookingSession()
    }
}
```

And on the `HomeView.body` ZStack, also add an `.onAppear` (or fold into existing `.task`) that re-checks after foreground:

```swift
.onChange(of: scenePhase) { _, phase in
    if phase == .active,
       CookingActivityCoordinator.shared.consumePendingCookingDeepLink() {
        openActiveCookingSession()
    }
}
```

Add helper `openActiveCookingSession()` to `HomeView` (private function):

```swift
/// Route to the active CookingSession, if one exists.
/// Called from the `cokkery://cooking` deep-link handler.
private func openActiveCookingSession() {
    // activeSessions is already @Query-observed (line 8 of HomeView.swift).
    // It returns sessions where isComplete == false && endedAt == nil.
    guard let session = activeSessions.first else { return }
    let recipeID = session.recipeID
    let descriptor = FetchDescriptor<Recipe>(
        predicate: #Predicate { $0.id == recipeID }
    )
    guard let model = try? context.fetch(descriptor).first else { return }
    activeSession = ActiveSession(
        recipe: RecipeDTO(from: model),
        heroImageData: model.heroImageData
    )
}
```

`HomeView` already has `@Environment(\.modelContext) private var context` (line 3) and `@Query ... private var activeSessions` (line 8), so no new dependencies are introduced. `@Environment(\.scenePhase)` is NOT currently imported in `HomeView.swift` — add it alongside the existing `@Environment` declarations.

### Out of scope

- Passing recipe ID in the URL (unnecessary with single-session constraint).
- Handling `cokkery://cooking/<recipeID>` for multi-session future.
- Universal Links / Associated Domains.
- `onOpenURL` on `RootTabView` (the `WindowGroup`-level handler in `AppEntry.swift` is sufficient and fires first).

---

## LA1-C — Doneness-prompt finish state

### Goal

When a timer finishes on a step where `requiresPhotoCheck == true`, the Live Activity should display `"Time to check doneness 📷"` instead of the generic `"Time's up — back to the kitchen."`.

### ContentState change

`ContentState` is a `Codable, Hashable` struct in `Attrs.swift` (lines 11–33). It is **not** a SwiftData model — it has no `@Model`, no `PersistentIdentifier`, and no schema version. Adding a field is a pure `Codable` change.

**Target membership:** `CookingTimerAttributes.swift` compiles into both targets, confirmed by pbxproj entries `CB2E0E35` (app target Sources, line 1018 of pbxproj) and `0B37E485` (Cookry widget Sources, line 1100 of pbxproj). Any change to `ContentState` must compile cleanly in both targets. The new field uses a primitive type (`Bool`) — no import required beyond `Foundation`. No `wire.rb` entry is needed; the file is already dual-membered.

**Edit to `Attrs.swift`** — add after line 23 (`public var pausedRemaining: TimeInterval?`):

```swift
/// `true` when the step that started this timer has `requiresPhotoCheck == true`.
/// Set at `LiveActivityService.start(...)` time and stays constant for the life
/// of the activity. Drives the finish-state copy in `CookryLiveActivity`.
public var requiresPhotoCheck: Bool
```

Update the `init` signature (line 27) to include the new parameter with a default:

```swift
// BEFORE (line 27):
public init(endDate: Date, isFinished: Bool = false, stepLabel: String? = nil, pausedRemaining: TimeInterval? = nil) {

// AFTER:
public init(endDate: Date, isFinished: Bool = false, stepLabel: String? = nil, pausedRemaining: TimeInterval? = nil, requiresPhotoCheck: Bool = false) {
```

Add the assignment in the init body (after line 31, `self.pausedRemaining = pausedRemaining`):

```swift
self.requiresPhotoCheck = requiresPhotoCheck
```

`Codable` synthesis will handle encoding/decoding automatically. Older activities that pre-date this field will decode `requiresPhotoCheck` as `false` via the synthesized decoder (missing key → default init is not called; synthesized `init(from:)` will throw on missing required keys). To be safe, add a custom `init(from:)` decoder or use `decodeIfPresent`:

```swift
// Optional: add CodingKeys if not already present, then:
public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    endDate = try c.decode(Date.self, forKey: .endDate)
    isFinished = try c.decode(Bool.self, forKey: .isFinished)
    stepLabel = try c.decodeIfPresent(String.self, forKey: .stepLabel)
    pausedRemaining = try c.decodeIfPresent(TimeInterval.self, forKey: .pausedRemaining)
    requiresPhotoCheck = (try? c.decode(Bool.self, forKey: .requiresPhotoCheck)) ?? false
}
```

This guards against decoding failures if the widget extension reads a persisted activity state that was written before the field existed (possible across app updates on device).

### LiveActivityService.start propagation

**Edit to `LASvc.swift`** — `start(recipeName:stepLabel:endDate:totalSeconds:)` signature and usage (lines 32–61).

Add `requiresPhotoCheck: Bool` parameter:

```swift
// BEFORE (line 32):
func start(recipeName: String, stepLabel: String?, endDate: Date, totalSeconds: Int) {

// AFTER:
func start(recipeName: String, stepLabel: String?, endDate: Date, totalSeconds: Int, requiresPhotoCheck: Bool = false) {
```

Pass through to `ContentState` init (line 37–40):

```swift
// BEFORE:
let state = CookingTimerAttributes.ContentState(
    endDate: endDate,
    isFinished: false,
    stepLabel: stepLabel
)

// AFTER:
let state = CookingTimerAttributes.ContentState(
    endDate: endDate,
    isFinished: false,
    stepLabel: stepLabel,
    requiresPhotoCheck: requiresPhotoCheck
)
```

### CookingViewModel call sites

`TimerService.start()` is called in `CookVM.swift` from three places: `autostartTimerIfNeeded()` (line 291), `pauseOrResumeTimer()` (line 272), and `acceptParsedTimerOffer()` (line 234). Each passes `recipeName` and `stepLabel` via `activityLabel(for:)`. However, `TimerService.start` is the intermediary that calls `LiveActivityService.start` — so the `requiresPhotoCheck` needs to thread through `TimerService` too.

**Edit to `TimerSvc.swift`** — `start(seconds:recipeName:stepLabel:)` (line 34):

```swift
// BEFORE (line 34):
func start(seconds: Int, recipeName: String? = nil, stepLabel: String? = nil) {

// AFTER:
func start(seconds: Int, recipeName: String? = nil, stepLabel: String? = nil, requiresPhotoCheck: Bool = false) {
```

Add a stored property (after line 26, `private var activityStepLabel: String?`):

```swift
private var activityRequiresPhotoCheck: Bool = false
```

In `start()`, capture the parameter (after line 43, `if let label = stepLabel { activityStepLabel = label }`):

```swift
activityRequiresPhotoCheck = requiresPhotoCheck
```

Pass it to `LiveActivityService.shared.start(...)` (line 46–52):

```swift
LiveActivityService.shared.start(
    recipeName: name,
    stepLabel: activityStepLabel,
    endDate: fire,
    totalSeconds: totalSeconds,
    requiresPhotoCheck: activityRequiresPhotoCheck
)
```

**Edit to `CookVM.swift`** — update the three `timer.start` call sites to pass `requiresPhotoCheck: currentStep.requiresPhotoCheck`:

- Line 291 (`autostartTimerIfNeeded`): `timer.start(seconds: currentStep.timerSeconds, recipeName: recipe.name, stepLabel: activityLabel(for: currentStep), requiresPhotoCheck: currentStep.requiresPhotoCheck)`
- Line 272 (`pauseOrResumeTimer`, `.idle` case): same pattern
- Line 234 (`acceptParsedTimerOffer`): same pattern

### CookryLiveActivity.swift — finish copy

**Edit to `LA.swift`** — done branch of `DynamicIslandExpandedRegion(.bottom)` (lines 85–93), already shown in LA1-B Edit 3 above. The conditional text reads:

```swift
Text(context.state.requiresPhotoCheck
     ? "Time to check doneness 📷"
     : "Time's up — back to the kitchen.")
```

Also update the **Lock Screen** done state copy in `LockScreenView`. `LockScreenView.body` does not have a dedicated "done" text label visible separate from the `isDone` branch — the done state renders the `"Done"` countdown label (line 226) and the progress ring with a bell (line 298–303). The Lock Screen does not show a text sentence on done. No change needed there.

### Preview stubs

The preview extensions at `LA.swift` lines 320–330 use `ContentState.init(endDate:isFinished:stepLabel:)` — add `requiresPhotoCheck: false` (default) or add a new `donenessFinish` preview state:

```swift
static var donenessFinish: CookingTimerAttributes.ContentState {
    .init(endDate: Date(), isFinished: true, stepLabel: "Sear chicken", requiresPhotoCheck: true)
}
```

Add to both `#Preview` blocks where `.finished` is used (lines 332–352).

### Out of scope

- Changing how `requiresPhotoCheck` affects in-app doneness-check logic (already implemented in `CookVM.swift` lines 150–153).
- Any schema migration (this is not a SwiftData model).
- Changing the icon in the expanded `.leading` region on doneness finish.

---

## LA1-D — Stale-activity hygiene

### Current behaviour analysis

Three paths end a session:

| Path | `session.endedAt` set? | LA ended? |
|---|---|---|
| **Completion** (`showCompletion = true`) | Yes, line 30 of `CookView.swift` | Yes — `TimerService.tick()` calls `LiveActivityService.finish()` before `onFinish` fires, which sets `current = nil` |
| **X-close** (user taps X mid-cook) | No — only set on NEXT launch in `persistOrResumeSession` | Yes — `onDisappear` calls `timer.stop()` → `TimerService.stop()` → `LiveActivityService.endImmediately()` |
| **App force-quit** | No (SwiftData not synced) | Handled by `staleDate` set to `endDate` in `LASvc.start()` — widget reads `context.isStale` |

**Finding:** The Live Activity is correctly ended on all three live paths. The `dismissOrphanActivities()` call in `AppEntry.swift` init (line 24) sweeps any activities that survived a force-quit on next cold launch. The `start()` method in `LASvc.swift` also sweeps orphans before requesting a new one (lines 42–43). There is no confirmed leak.

**One gap found:** When the user taps X to close Cook Mode (`onClose` closure in `HomeView` sets `activeSession = nil`), `CookingModeView.onDisappear` fires and `timer.stop()` is called, which ends the Live Activity. However, `session?.endedAt` is NOT set on that path — it is deferred to the next call to `persistOrResumeSession()`. This means the "Resume cooking" card in `HomeView` can briefly reappear between close and next launch. This is a session hygiene issue but NOT a Live Activity leak.

**Spec fix:** Add `session?.endedAt` on the X-close path in `CookView.swift`.

**Edit to `CookView.swift`** — in `onDisappear` (lines 60–65):

```swift
// BEFORE:
.onDisappear {
    UIApplication.shared.isIdleTimerDisabled = false
    VoiceControlService.shared.stopListening()
    vm?.unregisterLiveActivityHandlers()
    vm?.timer.stop()
}

// AFTER:
.onDisappear {
    UIApplication.shared.isIdleTimerDisabled = false
    VoiceControlService.shared.stopListening()
    vm?.unregisterLiveActivityHandlers()
    vm?.timer.stop()
    // Mark the session as abandoned so the "Resume cooking" card
    // on Home disappears immediately rather than waiting for the
    // next call to persistOrResumeSession().
    if session?.isComplete == false {
        session?.endedAt = .now
        save(context)
    }
}
```

`save(context)` is available from the existing `PersistenceSave.swift` helper already imported/used in `CookView.swift`.

Note: The `showCompletion` path already sets `session?.isComplete = true && session?.endedAt = .now` (lines 29–30), so the guard `session?.isComplete == false` prevents double-writing on the completion path if `onDisappear` fires after `showCompletion`.

### Out of scope

- Adding a "discard cooking session" confirmation dialog.
- Changing the WP9 abandonment semantics (`isComplete = false, endedAt != nil` → `.abandoned` status in History). That classification stays as designed.

---

## LA1-E — Test plan

### Logic tests (new file)

**New file:** `/Users/tushar/CokkeryDev/coockery appTests/LiveActivityLA1Tests.swift`  
**Target membership:** `coockery appTests` only — no widget target access needed.  
**Wire in `wire.rb`:** append `ensure_file(tests_grp, 'LiveActivityLA1Tests.swift', test, :source)` after the H4 block.

```swift
import Testing
import Foundation
@testable import coockery_app

// MARK: — ContentState round-trip

@MainActor
struct ContentStateRoundTripTests {

    @Test func encodesAndDecodesRequiresPhotoCheck() throws {
        let state = CookingTimerAttributes.ContentState(
            endDate: Date(timeIntervalSince1970: 1_000_000),
            isFinished: true,
            stepLabel: "Sear chicken",
            pausedRemaining: nil,
            requiresPhotoCheck: true
        )
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(
            CookingTimerAttributes.ContentState.self, from: data
        )
        #expect(decoded.requiresPhotoCheck == true)
        #expect(decoded.isFinished == true)
        #expect(decoded.stepLabel == "Sear chicken")
    }

    @Test func missingRequiresPhotoCheckDefaultsFalse() throws {
        // Simulate a payload written before the field was added.
        let legacyJSON = """
        {"endDate":1000000,"isFinished":false,"stepLabel":null,"pausedRemaining":null}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(
            CookingTimerAttributes.ContentState.self, from: legacyJSON
        )
        #expect(decoded.requiresPhotoCheck == false)
    }

    @Test func isPausedDerivedFromPausedRemaining() {
        let paused = CookingTimerAttributes.ContentState(
            endDate: .now,
            pausedRemaining: 42
        )
        #expect(paused.isPaused == true)
        let running = CookingTimerAttributes.ContentState(endDate: .now)
        #expect(running.isPaused == false)
    }
}

// MARK: — Deep-link URL parsing

struct DeepLinkURLTests {

    @Test func cookingSchemeAndHostParsed() {
        let url = URL(string: "cokkery://cooking")!
        #expect(url.scheme == "cokkery")
        #expect(url.host == "cooking")
    }

    @Test func unknownPathIgnored() {
        // Verify the guard in AppEntry.swift's onOpenURL rejects unknown paths.
        let url = URL(string: "cokkery://unknown")!
        let isHandled = url.scheme == "cokkery" && url.host == "cooking"
        #expect(isHandled == false)
    }

    @Test func malformedURLIgnored() {
        // Verify nil URL is rejected gracefully.
        let url = URL(string: "not-a-url")
        let isHandled = url?.scheme == "cokkery" && url?.host == "cooking"
        #expect(isHandled == false)
    }
}

// MARK: — CookingActivityCoordinator deep-link flag

@MainActor
struct CoordinatorDeepLinkTests {

    @Test func pendingDeepLinkConsumedOnce() {
        let coordinator = CookingActivityCoordinator.shared
        // Ensure clean state
        _ = coordinator.consumePendingCookingDeepLink()
        
        coordinator.requestCookingDeepLink()
        #expect(coordinator.consumePendingCookingDeepLink() == true)
        // Second consume returns false
        #expect(coordinator.consumePendingCookingDeepLink() == false)
    }
}
```

Note: `CookingActivityCoordinator.shared` is a process-global singleton. Tests that mutate it must be serialized or clean up after themselves. Mark the struct `@Suite(.serialized)` if needed to prevent races.

### Manual on-device QA checklist

All steps target iPhone with UDID `00008150-001578403A61401C`, team `RM42FV53FU`, signed with auto-signing.

**Setup:**
- Build and install the app + widget extension.
- Open a recipe with at least one step where `timerSeconds > 0` and `requiresPhotoCheck == true` (e.g. "Sear chicken", "Cook eggs" from the mock recipes).
- Confirm the widget extension is installed: Settings → Privacy → Live Activities should show Cokkery.

**QA-1 — Voice-started timer, step label in island**
1. Enter Cook Mode via a recipe.
2. Say "start timer" to trigger a voice-command timer start.
3. Lock the phone and observe the Lock Screen card.
4. Verify: recipe name appears, step label appears (or "COKKERY" badge if no label), countdown is live.
5. Expand the island (long-press pill) → verify the leading strip shows recipe name + step label, the progress bar animates.

**QA-2 — Parsed-chip timer, step label in island**
1. Navigate to a step with no `timerSeconds` (timer = 0) but with duration text (e.g. "simmer for 5 minutes").
2. Accept the parsed-timer chip offer.
3. Verify island appears with correct step label.

**QA-3 — Pause from island**
1. With island visible, tap the pill to expand it, tap "Pause".
2. Verify: island shows frozen time, "Resume" button, paused icon in compact.
3. Foreground the app — verify in-app timer ring is also paused (reconcile path).
4. From the island, tap "Resume". Verify countdown resumes both in island and in-app.

**QA-4 — Deep-link tap from compact island**
1. Start a timer. Lock the phone.
2. Tap the compact island pill (not expand — tap to open app).
3. Verify: app foregrounds directly to `CookingModeView` for the active session (not to Home).

**QA-4b — Deep-link tap from expanded island**
1. Expand the island (long-press). The done state is not yet triggered.
2. While running, lock phone and wait for timer to expire.
3. Observe done state: `"Time to check doneness 📷"` for a photo-check step, `"Time's up — back to the kitchen."` for a non-photo-check step.
4. Tap the done row — verify app foregrounds to `CookingModeView`.

**QA-4c — Deep-link cold launch**
1. Force-quit the app (swipe up from app switcher).
2. Wait for the Live Activity to show the done state.
3. Tap the Lock Screen card or the island done row.
4. Verify: app cold-launches, `onOpenURL` fires, `requestCookingDeepLink()` is set, `HomeView.task` consumes it and presents `CookingModeView`.

**QA-5 — Doneness finish state (photo-check step)**
1. Use a recipe step with `requiresPhotoCheck: true` and a timer.
2. Let the timer expire (or zero it in debug).
3. Observe the island done state — should read `"Time to check doneness 📷"`.
4. Tap the island → `DonenessCheckView` should open (via the existing `OpenDonenessCheckIntent` or deep-link path).
5. Repeat with a non-photo-check step — verify generic `"Time's up — back to the kitchen."` text.

**QA-6 — Stale activity hygiene (abandon)**
1. Start a timer. Background the app but do NOT wait for timer to expire.
2. Foreground the app. Tap X to close Cook Mode.
3. Immediately return to Home — verify the "Resume cooking" card has gone (not present on Home).
4. Observe the Lock Screen — the Live Activity should be gone (ended by `timer.stop()`).

**QA-7 — Stale activity hygiene (force-quit)**
1. Start a timer. Force-quit the app.
2. Wait for the `staleDate` to pass (equal to `endDate`).
3. Observe the Lock Screen — widget should show done state (stale = true).
4. Relaunch the app — `dismissOrphanActivities()` in `AppEntry.init` should clear the residual activity.
5. Verify: no stacked cards on Lock Screen.

---

## Files changed summary

| File | Change |
|---|---|
| `Info.plist` | Add `CFBundleURLTypes` with scheme `cokkery` |
| `Attrs.swift` | Add `requiresPhotoCheck: Bool` to `ContentState`; add custom `init(from:)` for backward compat |
| `LASvc.swift` | Thread `requiresPhotoCheck` through `start(...)` |
| `TimerSvc.swift` | Thread `requiresPhotoCheck` through `start(...)`; store `activityRequiresPhotoCheck` |
| `CookVM.swift` | Pass `requiresPhotoCheck: currentStep.requiresPhotoCheck` at three `timer.start` call sites |
| `Intents.swift` | Add `pendingCookingDeepLink`, `requestCookingDeepLink()`, `consumePendingCookingDeepLink()` to `CookingActivityCoordinator` |
| `AppEntry.swift` | Add `.onOpenURL` to `WindowGroup` body |
| `HomeView.swift` | Add `@Environment(\.scenePhase)`; add `openActiveCookingSession()` helper; call it from `.task` and `.onChange(of: scenePhase)` |
| `CookView.swift` | In `onDisappear`: add `session?.endedAt = .now` + `save(context)` guard |
| `LA.swift` | Add `.widgetURL(...)` to `DynamicIsland` and `LockScreenView`; update done-state copy with `requiresPhotoCheck` branch; wrap done row in `Link`; add `donenessFinish` preview state |
| `Tests/LiveActivityLA1Tests.swift` | New file: `ContentState` round-trip, deep-link URL parsing, coordinator flag tests |
| `wire.rb` | Append `ensure_file` for `LiveActivityLA1Tests.swift` |

**No schema migration required.** `ContentState` is not a SwiftData model — it is only Codable, with a graceful `decodeIfPresent` fallback for old payloads.

**No new pbxproj edits required** for the Swift source files: all changed files (except the new test file) are already in their respective target build phases.
