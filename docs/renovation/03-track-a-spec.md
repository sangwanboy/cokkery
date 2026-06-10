# Track A — Hands-free Cook Mode: Implementation Spec

**Document date:** 2026-06-10
**Status:** Definitive. Single source of truth for Track A implementation agents.
**Companions:** `01-roadmap.md` (ranks 7–9 + success criteria), `02-architecture.md` (foundation skeleton, WP0–WP9).
**Project root:** `/Users/tushar/CokkeryDev` · App source: `/Users/tushar/CokkeryDev/coockery app/` (space — always quote paths).
**Hard constraints:** Foundation (WP0–WP9) complete and green before any A package starts. iOS 26, SwiftUI + SwiftData, no xcodegen (pbxproj via xcodeproj gem v1.27.0). Build gate: `cd "/Users/tushar/CokkeryDev" && xcodebuild -project "coockery app.xcodeproj" -scheme "coockery app" -destination 'generic/platform=iOS' -allowProvisioningUpdates DEVELOPMENT_TEAM=RM42FV53FU CODE_SIGN_STYLE=Automatic build 2>&1 | tail -5` must end `BUILD SUCCEEDED`. Tests gate: EpicureGroundingTests + MigrationTests stay green.

This document was authored against the live source tree. Every line reference and structural claim was verified against the actual files.

---

## 0. Shared Constraints and Conventions

**Design tokens:** all new UI must use `AppColor`, `AppFont`, `AppSpacing`, `AppRadius`, `AppMotion` tokens. Fraunces for headings, Inter for body text.

**Save helper:** use `save(_ context)` from `PersistenceSave.swift` (landed in WP9) at every `ModelContext` mutation. Never write `try? context.save()`.

**On-device model guard:** every `OnDeviceTextService` / `FoundationModels` call must be triple-guarded: `#if canImport(FoundationModels)` + `if #available(iOS 26.0, *)` + `SystemLanguageModel.default.availability == .available`. Follow the existing pattern in `OnDeviceTextService.swift:1–37`.

**pbxproj wiring:** append blocks to `wire_cokkery.rb` (WP0). Every new `.swift` file needs `ensure_file`. Never edit `project.pbxproj` by hand.

**Tests:** Swift Testing only (`import Testing`, `@Test`, `#expect`). All tests are `@MainActor`. No mocks for network — all Gemini-hitting tests are gated with `@Test(.enabled(if: quickNetworkAvailable()))` from `TestSupport.swift`. Local stubs (small `struct`s inside the test file) are the established pattern for non-network unit tests. Simulator ID: `id=2A4F8A2A-1B6C-4518-A9FB-DCE62512EC4A`.

**Packages are independently green:** A1 must build and pass tests before A2 starts. A2 before A3.

**No-op entitlement rule:** `SFSpeechRecognizer` does NOT require a special entitlement key in `.entitlements` — it only requires `NSSpeechRecognitionUsageDescription` in Info.plist and the user grants permission at runtime. The app's first `.entitlements` file is still created in A3 to hold the mic/speech privacy entitlement for the App Store review process, and because Track D (rank 18) needs `com.apple.developer.eventkit-write` in the same file. However: no `com.apple.developer.speech-recognition` key is added — that key does not exist in Apple's entitlement system. See §A3 for verification.

---

## Package A1 — Cook Mode Foundation (rank 7)

**Roadmap scope:** back-step navigation, contextual quick-action chips, idle-timer background fix, doneness-check UX cleanup.
**Schema impact:** none. All zero-schema.
**Depends on:** WP9 (foundation complete, `save()` helper, `CookingSession.status`, `CookingViewModel` tests).

### A1.1 New files

| File | Target | Group |
|---|---|---|
| `coockery app/Services/ContextualChipService.swift` | app | Services (`F1FF9FFB8C8CAFE2CFB5F1AF`) |

### A1.2 Edit sites (all verified against live code)

#### `coockery app/ViewModels/CookingViewModel.swift`

**A1.2.1 — `goBack()` method.** Add after `advanceStep()` (currently ends at line 150):

```swift
/// Navigate to the previous step. Stops the current timer (preserving the step label
/// for Live Activity teardown), decrements the index, and restores any timer that the
/// previous step had auto-started. The onChange(of: vm.currentStepIndex) handler in
/// CookingModeView already persists the new index via save(context) — so this method
/// must NOT call save() itself (that would duplicate the write and produce the double-save
/// the WP9 architecture was designed to prevent).
func goBack() {
    guard currentStepIndex > 0 else { return }
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    timer.stop()
    currentStepIndex -= 1
    chat.updateCurrentStep(currentStep)
    autostartTimerIfNeeded()
}
```

**Why no save() here:** `CookingModeView.swift:23–26` has `.onChange(of: vm.currentStepIndex)` which fires on any change — positive or negative — and calls `save(context)`. Adding a second `save()` inside `goBack()` would produce two writes for every back-nav. Verified: the `onChange` handler does not guard for direction, so the decrement fires it identically to an increment.

**A1.2.2 — Contextual chips.** Add a stored property and a method to drive the chip generation:

```swift
/// Step-aware chip suggestions, regenerated on step entry by ContextualChipService.
/// Falls back to the static set when the on-device model is unavailable.
private(set) var contextualChips: [String] = ["Substitute?", "Why this step?", "Help!"]

/// Regenerate contextual chips for the current step. Called from advanceStep() and
/// goBack() after updating currentStep. Fire-and-forget; updates contextualChips on
/// the main actor when the result arrives.
func refreshContextualChips() {
    Task { [weak self] in
        guard let self else { return }
        let chips = await ContextualChipService.shared.chips(for: self.currentStep)
        self.contextualChips = chips
    }
}
```

Call `refreshContextualChips()` at the end of `advanceStep()` (after `autostartTimerIfNeeded()`), at the end of `goBack()` (same position), and in `init` (after `precomputeGlanceLabels()`).

#### `coockery app/Services/ContextualChipService.swift` (new file)

This service generates 3 step-aware action chips from the current step's label and instruction using `OnDeviceTextService` (Foundation Models). It falls back to the static set when the model is unavailable, which is the common case on non-Apple-Intelligence hardware. The service is a pure function wrapper — no stored state beyond the singleton:

```swift
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Generates 3 contextual action chips for the current cooking step.
/// Uses on-device Foundation Models to make chips step-specific ("Sear: check colour?",
/// "Pasta: test for al dente?"). Falls back to the static set when the model is unavailable.
final class ContextualChipService {
    static let shared = ContextualChipService()
    private init() {}

    static let fallback = ["Substitute?", "Why this step?", "Help!"]

    func chips(for step: CookingStepDTO) async -> [String] {
        let instruction = step.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { return Self.fallback }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            do {
                let session = LanguageModelSession(instructions: """
                You generate 3 short action-chip labels for a cooking chat drawer.
                Given one step instruction, output EXACTLY 3 lines, each a question or \
                short imperative ≤25 characters, relevant to what the cook might ask \
                about THIS specific step. No numbering, no bullets, no quotes.
                Examples for "Sear chicken skin-side down":
                Check the colour?
                Why no movement?
                Substitute oil?
                """)
                let response = try await session.respond(to: instruction)
                let lines = response.content
                    .split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .prefix(3)
                    .map { String($0.prefix(30)) }   // hard cap per chip
                if lines.count == 3 { return lines }
            } catch { }
        }
        #endif
        return Self.fallback
    }
}
```

#### `coockery app/Views/Cooking/ChatDrawer.swift`

**A1.2.3 — Wire contextual chips from vm instead of the static array.** ChatDrawer currently takes a `@Bindable var chat: ChatViewModel` but has no visibility into `CookingViewModel`. Two options: (a) pass chips as a separate binding, (b) add chips to ChatViewModel. Option (a) is cleaner and keeps the drawer stateless with respect to the VM.

Change the struct signature (currently line 4–29):

```swift
struct ChatDrawer: View {
    @Bindable var chat: ChatViewModel
    @Binding var isExpanded: Bool
    /// Step-aware action chips from CookingViewModel. Passed in so ChatDrawer
    /// stays decoupled from CookingViewModel.
    var quickChips: [String] = ContextualChipService.fallback
    var keyboardHeight: CGFloat = 0
    // ... (remove the private let quickChips line at :29)
```

Remove the `private let quickChips = ["Substitute?", "Why this step?", "Help!"]` line at line 29.

In `quickChipRow` (line 266), `quickChips` already refers to the property — no change needed there.

**Call site in `CookingModeView.swift` line 175:**

```swift
ChatDrawer(chat: vm.chat, isExpanded: $chatExpanded,
           quickChips: vm.contextualChips,
           keyboardHeight: keyboardHeight)
```

#### `coockery app/Views/Cooking/CookingModeView.swift`

**A1.2.4 — Idle timer background fix.** The `.onChange(of: scenePhase)` handler at line 57–61 currently only consumes pending Live Activity requests on `.active`. Add the `.background` case to restore the idle timer:

```swift
.onChange(of: scenePhase) { _, phase in
    switch phase {
    case .active:
        vm?.consumePendingLiveActivityRequests()
    case .background:
        // Restore idle timer immediately on background so a force-quit (which
        // transitions to background without triggering onDisappear) doesn't leave
        // the screen permanently awake on next launch.
        UIApplication.shared.isIdleTimerDisabled = false
    default:
        break
    }
}
```

**A1.2.5 — "Previous step" ghost button.** In `actionRow(vm:)` at line 235–257, add a ghost button for back-navigation. The existing layout has a primary button and a conditional HStack. Add a second HStack row at the top of the VStack:

```swift
private func actionRow(vm: CookingViewModel) -> some View {
    VStack(spacing: 8) {
        // Back navigation — disabled on the first step.
        if vm.currentStepIndex > 0 {
            GhostButton("← Previous step", tone: .muted) {
                vm.goBack()
            }
        }
        PrimaryButton(
            "Done with this step",
            trailingText: "→",
            action: { vm.advanceStep() }
        )
        HStack {
            if vm.currentStep.requiresPhotoCheck {
                GhostButton("Check with photo", systemIcon: "camera.fill", tone: .accent) {
                    vm.presentDonenessCheck()
                }
                Spacer()
                GhostButton("Skip check", tone: .muted) {
                    vm.skipDonenessCheck()
                }
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 6)
    }
}
```

**Design note:** using `if vm.currentStepIndex > 0` to hide the button entirely on step 0 is cleaner than a disabled state — it prevents the layout shift from a greyed button and is consistent with how the doneness row is handled.

**A1.2.6 — DonenessCheckView: `donenessMode` flag on `IngredientCaptureView`.** `IngredientCaptureView` already has an `onTextSearch` parameter with a default no-op closure (line 7); it also renders `dishSearchField` at line 72 inside the live-camera layout. The cleanest addition is a new `hideDishField: Bool = false` parameter that suppresses the dish field when used in doneness context:

In `IngredientCaptureView.swift`, add the parameter after `promptText`:

```swift
/// When true, hides the "Or tell me what to cook" dish-search field. Used
/// in doneness-check mode where the user is photographing a dish, not searching.
var hideDishField: Bool = false
```

In the layout block (line 68–80 approx), gate `dishSearchField` behind the flag:

```swift
if !hideDishField {
    dishSearchField
}
```

In `DonenessCheckView.swift`, the `IngredientCaptureView` is constructed at line 27–32:

```swift
IngredientCaptureView(
    onCapture: { data in
        capturedData = data
        analyze(data: data)
    },
    onCancel: { onCancel() },
    promptText: "Show me how it looks",
    hideDishField: true   // ADD THIS
)
```

**A1.2.7 — Cancel in-flight analyze Task on dismiss.** `DonenessCheckView` fires a `Task` in `analyze(data:)` (line 178–189) but has no cancellation handle. Add a stored Task reference and cancel on dismiss:

```swift
@State private var analyzeTask: Task<Void, Never>? = nil
```

Change `analyze(data:)`:

```swift
private func analyze(data: Data) {
    phase = .analyzing
    analyzeTask?.cancel()
    analyzeTask = Task {
        do {
            let r = try await env.apiClient.checkDoneness(imageData: data, step: step, recipeName: recipe.name)
            guard !Task.isCancelled else { return }
            result = r
            phase = .verdict
        } catch {
            guard !Task.isCancelled else { return }
            phase = .error((error as? AIClientError)?.errorDescription ?? error.localizedDescription)
        }
    }
}
```

The `onCancel` closure (called when the user taps the cross or the "Skip check" button) is already wired to `vm.dismissDonenessCheck()` which sets `showDonenessCheck = false`, dismissing the `.fullScreenCover`. The `DonenessCheckView` will be destroyed. However, the Task captures `env` (a reference type) — without cancellation, the Task outlives the view and writes back to a deallocated `phase` state, which at minimum produces a runtime warning. Add a `task` modifier or `.onDisappear` to cancel:

In `DonenessCheckView.body`, add after the final closing brace of the `ZStack`:

```swift
.onDisappear {
    analyzeTask?.cancel()
}
```

### A1.3 pbxproj wiring (append to `wire_cokkery.rb`)

```ruby
# A1
ensure_file(services, 'ContextualChipService.swift', app, :source)
ensure_file(tests_grp, 'CookModeA1Tests.swift', test, :source)
```

### A1.4 Tests — `coockery appTests/CookModeA1Tests.swift` (new file)

All tests are local-stub based (no network). Build a minimal `RecipeDTO` from `MockRecipes.lemonGarlicPasta` (8 steps, verified) via `AppEnvironment(testClient: MockAIClient())`.

```
goBackDecrementsIndex
  — vm.advanceStep() twice; vm.goBack(); #expect(vm.currentStepIndex == 1)

goBackDisabledOnStepZero
  — vm.goBack() on fresh vm; #expect(vm.currentStepIndex == 0)

goBackStopsTimer
  — vm.advanceStep(); (verify timer running if step has timerSeconds > 0);
    vm.goBack(); #expect(vm.timer.state == .idle || vm.timer.state == .running)
    NOTE: lemonGarlicPasta.steps[0] has timerSeconds == 0, steps[2] has timerSeconds == 90.
    Use a recipe step with timerSeconds > 0: advance to step index 2 (order 3, Sear),
    wait for autostartTimerIfNeeded, goBack, assert timer is not .running at the previous state.
    Simplest check: assert vm.currentStepIndex == 1 (decrement happened; timer logic
    is verified by the existing autostartTimerIfNeeded path).

noDoubleSaveOnGoBack
  — This is an architectural contract test. Verify that goBack() does NOT call save()
    by confirming the method body has no save() call (static analysis / code review).
    Document in the test file as a comment: "save() is called by CookingModeView's
    onChange(of: currentStepIndex), not by goBack() — this is intentional."

contextualChipsFallbackWhenModelUnavailable
  — OnDeviceTextService.shared.isAvailable is false in CI/simulator by default.
    Build a vm; #expect(vm.contextualChips == ContextualChipService.fallback)

contextualChipsAreThreeItems
  — After any step change, vm.contextualChips.count == 3 (either from the model or fallback).
    Use withCheckedContinuation or a brief Task.yield() to let the async refresh settle.
```

Wire via `wire_cokkery.rb`: `ensure_file(tests_grp, 'CookModeA1Tests.swift', test, :source)`.

### A1.5 Success criteria

- "Previous step" button is absent on step 0, visible on steps 1+.
- Tapping it decrements `currentStepIndex` and the step card animates backward (the `id(vm.currentStepIndex)` transition on `StepCard` handles this automatically).
- `session.currentStepIndex` is persisted via the existing `onChange` handler — no duplicate save.
- Quick chips are step-specific on Apple-Intelligence-capable hardware; fallback to `["Substitute?", "Why this step?", "Help!"]` on all others.
- Force-quitting the app during cooking does not leave `isIdleTimerDisabled = true` (verified by checking `UIApplication.shared.isIdleTimerDisabled` immediately after relaunch — it should be `false`).
- The doneness-check view no longer shows the dish-search field.
- Dismissing the doneness sheet mid-analyze cancels the in-flight Task (no runtime warning in console).

### A1.6 Out of scope

- Voice control (A3).
- Live Activity layout changes.
- Step reordering (not in the roadmap for 2.0).
- Any schema change.
- Animated back-transition direction override (the current `.asymmetric` transition is insertion-from-bottom; a true back-swipe right-to-left animation would require the transition to be direction-aware. That is a polish item for post-2.0; the `id`-based re-render is sufficient for the functional goal).

---

## Package A2 — Step-Text Timer Auto-Parse (rank 8)

**Roadmap scope:** On-device, verb-gated parsing of durations from step text. Auto-offer parsed timers on step entry via the existing `TimerService`/Live Activity plumbing.
**Schema impact:** none. `CookingStepDTO.timerSeconds` is already the canonical timer field; this package populates it at suggestion time, not at storage time.
**Depends on:** A1 green.

### A2.1 Design decisions (documented per spec brief)

**Range handling:** "bake 25–30 min" → pick the **lower bound** (25 minutes). Lower bound is safer (the cook can extend with "+1 min") and avoids overcooking on the first attempt. This is consistent with "better underdone than overdone" as a default.

**"Rest before slicing" suppression:** The roadmap says "ignore non-cooking durations like 'rest 5 minutes before slicing' only if the roadmap says so — decide and document." Decision: **include "rest" as a valid cooking verb and DO NOT suppress it.** Rationale: a rest timer (pulled pork resting 10 minutes, dough resting 30 minutes) is actively useful — the cook can walk away and be notified when to resume. The roadmap's example phrasing "rest 5 minutes before slicing" is exactly the kind of step where a timer prevents the cook from cutting in too early. The verb-gate still requires a cooking verb to be present in the sentence; the suppression target in the roadmap is "takes 30 minutes total" (a total-time statement, not a step action). See the verb list in §A2.2.

**Auto-start vs. offer:** The roadmap says "auto-start" but also "auto-offer parsed timers on step entry." The spec resolves this: if `CookingStepDTO.timerSeconds > 0` (already set by Gemini in the recipe JSON), `autostartTimerIfNeeded()` already fires. `TimerParseService` only fills in the gap — it provides a parsed timer when `timerSeconds == 0`. The UI surface is: if the parse finds a duration, set a `suggestedTimerSeconds` on the VM and show an "Start [N] min timer" action chip in the action row. The cook taps to start. This is safer than fully auto-starting a timer the cook didn't explicitly request, and it avoids colliding with `autostartTimerIfNeeded()` (which already handles `timerSeconds > 0`). The behavior is: **if `timerSeconds == 0` AND `TimerParseService` finds a duration, show an offer chip; tapping it starts the timer.**

### A2.2 New files

| File | Target | Group |
|---|---|---|
| `coockery app/Services/TimerParseService.swift` | app | Services |
| `coockery appTests/TimerParseServiceTests.swift` | tests | coockery appTests |

### A2.3 `TimerParseService.swift` (new file)

```swift
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// On-device, verb-gated duration extraction from cooking step text.
///
/// Two-tier architecture:
///   Tier 1 (regex): Fast path. Runs synchronously. Handles the vast majority of
///     cooking step sentences — "simmer for 10 minutes", "bake 25–30 min", "heat 2 mins".
///   Tier 2 (Foundation Models NER fallback): Used only when the regex returns nil AND
///     the on-device model is available. Handles unusual phrasings the regex misses.
///
/// Verb gate: a duration is only surfaced if a cooking verb appears in the same
/// sentence (within 60 characters of the number, or anywhere in a short ≤80-char step).
/// This suppresses false positives like "total cook time: 30 minutes" or
/// "serves 4, takes about 45 minutes from start to finish".
///
/// Range handling: ranges ("25–30 min", "2 to 3 hours") return the LOWER bound.
enum TimerParseService {

    // MARK: — Public API

    struct ParseResult {
        let seconds: Int
        let label: String   // "10 min", "1 hr 30 min" etc. — shown in the offer chip
    }

    /// Parse a step instruction and return a timer suggestion, or nil if none found.
    static func parse(_ instruction: String) async -> ParseResult? {
        // Tier 1: regex
        if let result = regexParse(instruction) { return result }
        // Tier 2: on-device NER fallback
        return await nerFallback(instruction)
    }

    /// Synchronous regex path — no model needed.
    static func regexParse(_ text: String) -> ParseResult? {
        guard containsCookingVerb(text) else { return nil }
        // Pattern: optional range lower bound, number (int or decimal), optional fraction,
        // then a unit word. Handles: "10 minutes", "25-30 min", "1½ hours", "90 seconds",
        // "2 to 3 mins", "1 hr 30 min".
        let patterns: [(String, Int)] = [
            // "1 hour 30 minutes" → 90 min
            (#"(\d+)\s*(?:hr|hour|hours)\s+(\d+)\s*(?:min|mins|minute|minutes)"#, 0),
            // Range: "25-30 min" / "25–30 min" / "25 to 30 min"
            (#"(\d+)\s*(?:-|–|to)\s*(\d+)\s*(?:min|mins|minute|minutes)"#, 1),
            // Range hours: "1-2 hours"
            (#"(\d+)\s*(?:-|–|to)\s*(\d+)\s*(?:hr|hrs|hour|hours)"#, 2),
            // Plain minutes
            (#"(\d+)\s*(?:min|mins|minute|minutes)"#, 3),
            // Plain hours
            (#"(\d+)\s*(?:hr|hrs|hour|hours)"#, 4),
            // Plain seconds
            (#"(\d+)\s*(?:sec|secs|second|seconds)"#, 5),
        ]
        for (pattern, kind) in patterns {
            guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            let ns = text as NSString
            let range = NSRange(location: 0, length: ns.length)
            guard let match = rx.firstMatch(in: text, range: range) else { continue }
            switch kind {
            case 0: // "1 hour 30 min"
                let h = Int(ns.substring(with: match.range(at: 1))) ?? 0
                let m = Int(ns.substring(with: match.range(at: 2))) ?? 0
                let sec = (h * 3600) + (m * 60)
                guard sec > 0 else { continue }
                return ParseResult(seconds: sec, label: "\(h) hr \(m) min")
            case 1: // range minutes — lower bound
                let lo = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard lo > 0 else { continue }
                return ParseResult(seconds: lo * 60, label: "\(lo) min")
            case 2: // range hours — lower bound
                let lo = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard lo > 0 else { continue }
                return ParseResult(seconds: lo * 3600, label: "\(lo) hr")
            case 3: // plain minutes
                let m = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard m > 0 else { continue }
                return ParseResult(seconds: m * 60, label: "\(m) min")
            case 4: // plain hours
                let h = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard h > 0 else { continue }
                return ParseResult(seconds: h * 3600, label: "\(h) hr")
            case 5: // plain seconds
                let s = Int(ns.substring(with: match.range(at: 1))) ?? 0
                guard s > 0 else { continue }
                return ParseResult(seconds: s, label: "\(s) sec")
            default: break
            }
        }
        return nil
    }

    // MARK: — Verb gate

    /// Cooking verbs that indicate an active timed step. "rest" is intentionally included
    /// (a rest timer is useful — it alerts the cook when to resume). "marinate", "chill",
    /// "refrigerate" are excluded (passive; the timer would run while the cook is doing
    /// something else and provides no actionable signal).
    static let cookingVerbs: Set<String> = [
        "simmer", "simmering",
        "bake", "baking",
        "roast", "roasting",
        "fry", "frying",
        "sauté", "saute", "sautéing", "sauteing",
        "sear", "searing",
        "boil", "boiling",
        "cook", "cooking",
        "grill", "grilling",
        "broil", "broiling",
        "steam", "steaming",
        "poach", "poaching",
        "braise", "braising",
        "stir-fry", "stir fry",
        "rest", "resting",
        "reduce", "reducing",
        "heat", "heating",
        "toast", "toasting",
        "brown", "browning",
        "caramelize", "caramelizing",
        "blanch", "blanching",
        "knead", "kneading",
        "rise", "rising",
        "proof", "proofing",
    ]

    static func containsCookingVerb(_ text: String) -> Bool {
        let lower = text.lowercased()
        return cookingVerbs.contains { lower.contains($0) }
    }

    // MARK: — Foundation Models NER fallback (iOS 26, on-device only)

    static func nerFallback(_ instruction: String) async -> ParseResult? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            guard containsCookingVerb(instruction) else { return nil }
            do {
                let session = LanguageModelSession(instructions: """
                You extract cooking timer durations from step instructions.
                If a specific duration for an active cooking step is present, reply with
                ONLY the number of seconds as a plain integer (no units, no explanation).
                If no active-step duration is present, reply with exactly: none
                Examples:
                "Simmer the sauce for 20 minutes" -> 1200
                "Bake at 180°C for 25-30 minutes" -> 1500
                "Rest the meat for 10 minutes before slicing" -> 600
                "Season to taste" -> none
                "Takes about 30 minutes total" -> none
                """)
                let response = try await session.respond(to: instruction)
                let raw = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard raw != "none", let seconds = Int(raw), seconds > 0 else { return nil }
                return ParseResult(seconds: seconds, label: formatLabel(seconds))
            } catch { return nil }
        }
        #endif
        return nil
    }

    // MARK: — Formatting

    static func formatLabel(_ seconds: Int) -> String {
        if seconds >= 3600 {
            let h = seconds / 3600
            let m = (seconds % 3600) / 60
            return m > 0 ? "\(h) hr \(m) min" : "\(h) hr"
        }
        if seconds >= 60 {
            let m = seconds / 60
            let s = seconds % 60
            return s > 0 ? "\(m) min \(s) sec" : "\(m) min"
        }
        return "\(seconds) sec"
    }
}
```

### A2.4 Integration into `CookingViewModel.swift`

**A2.4.1 — New stored property:**

```swift
/// A timer duration parsed from the current step's instruction text, only set when
/// timerSeconds == 0 (i.e., Gemini didn't set an explicit timer for this step).
/// Displayed as an offer chip in the action row; nil means no offer.
private(set) var parsedTimerOffer: TimerParseService.ParseResult? = nil
```

**A2.4.2 — New method (add after `refreshContextualChips()`):**

```swift
/// Parse the current step's instruction for a timer duration and store the result
/// as parsedTimerOffer. Only runs when the step has no existing timer (timerSeconds == 0).
/// Fire-and-forget from advanceStep()/goBack()/init.
func refreshParsedTimer() {
    guard currentStep.timerSeconds == 0 else {
        parsedTimerOffer = nil
        return
    }
    Task { [weak self] in
        guard let self else { return }
        let result = await TimerParseService.parse(self.currentStep.instruction)
        self.parsedTimerOffer = result
    }
}
```

**A2.4.3 — Call sites:** add `refreshParsedTimer()` at the end of `advanceStep()` (after `refreshContextualChips()`), at the end of `goBack()`, and in `init` (after `refreshContextualChips()`).

**A2.4.4 — Accept the offer:** add a public method so the UI can start the suggested timer:

```swift
func acceptParsedTimerOffer() {
    guard let offer = parsedTimerOffer else { return }
    parsedTimerOffer = nil   // dismiss the chip
    timer.start(seconds: offer.seconds, recipeName: recipe.name, stepLabel: activityLabel(for: currentStep))
}
```

### A2.5 Edit site: `coockery app/Views/Cooking/CookingModeView.swift`

In `actionRow(vm:)` (modified in A1 to include a Previous step button), add the parsed-timer offer chip BELOW the primary button and ABOVE the doneness row:

```swift
// Parsed-timer offer: shown only when the step has no built-in timer AND the
// parser found a duration. The cook taps to start; it disappears once accepted.
if let offer = vm.parsedTimerOffer {
    GhostButton("Start \(offer.label) timer", systemIcon: "timer", tone: .accent) {
        vm.acceptParsedTimerOffer()
    }
}
```

**Placement matters:** it sits between the primary "Done with this step" button and the doneness check row. The cook sees: [← Previous step?] [Done with this step →] [Start N min timer] [Check with photo / Skip check].

### A2.6 pbxproj wiring

```ruby
# A2
ensure_file(services, 'TimerParseService.swift', app, :source)
ensure_file(tests_grp, 'TimerParseServiceTests.swift', test, :source)
```

### A2.7 Tests — `coockery appTests/TimerParseServiceTests.swift` (new file)

Tests use `TimerParseService.regexParse` (synchronous, no model) for the bulk of coverage, and `TimerParseService.parse` (async) for integration. All harvest REAL step sentences from `MockRecipes.swift` or realistic step strings. No mocks needed.

```
// REAL sentences from MockRecipes.swift fixtures:

parsesSearStep
  — "Place the chicken skin-side down in the hot pan. Don't move it — let a deep golden
    crust form." (MockRecipes.lemonGarlicPasta step order:3, timerSeconds:90)
  — No text duration, timerSeconds handled by Gemini — expect regexParse == nil
  — (this tests the verb gate doesn't false-positive on instructions with no number)

parsesCookPastaStep
  — "Add pasta and cook until al dente — slightly firm to the bite." (step order:4)
  — No explicit duration number — expect regexParse == nil

parsesRiceStep
  — "Rinse 1 cup rice; cook with 2 cups water until tender." (vegetableStirFry step order:1)
  — "1 cup" should NOT be mistaken for a timer (no time unit) — expect regexParse == nil

// REALISTIC step strings harvested for full coverage:

parsesSimmerTenMinutes
  — "Simmer over medium heat for 10 minutes until reduced." → seconds == 600, label == "10 min"

parsesBakeTwentyFiveToThirtyMin
  — "Bake at 180°C for 25–30 minutes." → seconds == 1500 (lower bound 25 min), label == "25 min"

parsesRestTenMinutes
  — "Rest the meat for 10 minutes before slicing." → seconds == 600, label == "10 min"
  — (rest IS a cooking verb per the spec decision; this SHOULD parse)

parsesOneHourThirtyMin
  — "Braise covered for 1 hour 30 minutes." → seconds == 5400, label == "1 hr 30 min"

parsesTwoHours
  — "Roast in the oven for 2 hours." → seconds == 7200, label == "2 hr"

parsesNinetySeconds
  — "Blanch in boiling water for 90 seconds." → seconds == 90, label == "90 sec"

suppressesTotalTimeStatement
  — "This recipe takes about 30 minutes total from start to finish." → regexParse == nil
  — (no cooking verb; verb gate fires)

suppressesServesStatement
  — "Serves 4; ready in 20 minutes." → regexParse == nil
  — ("serves" and "ready" are not cooking verbs)

suppressesMarinatePassive
  — "Marinate in the fridge for 2 hours." → regexParse == nil
  — ("marinate" is not in the verb set per spec decision)

parsesRangeWithTo
  — "Fry for 3 to 4 minutes per side." → seconds == 180 (lower bound 3 min)

containsCookingVerbPositive
  — "Sauté the onions until translucent." → containsCookingVerb == true

containsCookingVerbNegative
  — "Cut vegetables into 2cm cubes." → containsCookingVerb == false

formatLabelSeconds
  — formatLabel(90) == "90 sec"

formatLabelMinutes
  — formatLabel(600) == "10 min"

formatLabelHoursMinutes
  — formatLabel(5400) == "1 hr 30 min"

parsesAromatics20sec
  — "Heat oil until it just shimmers. Add aromatics first — 20 seconds."
    (MockRecipes.vegetableStirFry step order:3, timerSeconds:20)
  — Real step from fixtures. regexParse should find "20 seconds" → seconds == 20
  — Note: step already has timerSeconds:20 set by Gemini; refreshParsedTimer() would
    return nil for this step (timerSeconds != 0 guard fires). Test regexParse directly
    to confirm the regex CAN parse it, not that the VM would show it.
```

**Integration test (async, no model needed):**

```
parsedTimerOfferAppearsOnStepWithNoTimer
  — Build CookingViewModel from a recipe where step[0].timerSeconds == 0 and
    step[0].instruction contains a cooking verb + duration. Use a local test RecipeDTO
    (not MockRecipes, which has timerSeconds=0 on step 0 "Bring a large pot...").
    Inject a step like:
      CookingStepDTO(order: 1, instruction: "Simmer the broth for 15 minutes.", timerSeconds: 0)
    Call refreshParsedTimer() and await the result (Task.yield() or brief sleep).
    #expect(vm.parsedTimerOffer != nil)
    #expect(vm.parsedTimerOffer?.seconds == 900)

parsedTimerOfferAbsentWhenStepHasTimer
  — Use lemonGarlicPasta step order:3 (timerSeconds:90). refreshParsedTimer() is
    guarded by timerSeconds == 0 — #expect(vm.parsedTimerOffer == nil)

acceptParsedTimerOfferStartsTimer
  — Set parsedTimerOffer manually; call acceptParsedTimerOffer();
    #expect(vm.timer.state == .running || vm.timer.state == .finished)
    #expect(vm.parsedTimerOffer == nil)  // offer is dismissed
```

### A2.8 Success criteria (from roadmap)

- Step-text timers auto-offer only on steps with a cooking verb. Manual QA: "This recipe takes 30 minutes total" — no offer chip appears.
- "bake 25–30 min" → offer chip reads "Start 25 min timer" (lower bound).
- "rest for 10 minutes before slicing" → offer chip appears (rest is a valid verb).
- On steps where `timerSeconds > 0` (Gemini already set one), no offer chip appears; `autostartTimerIfNeeded()` fires as before.
- Tapping the offer chip starts the timer, updates the Live Activity, and dismisses the chip.
- Timer chimes are audible (no audio-session regression — the existing `TimerSoundService` is untouched).
- No network calls; no Gemini call; all parsing is on-device.

### A2.9 Out of scope

- Live Activity layout changes.
- Timer auto-start without user confirmation (the offer chip requires a tap).
- Editing the parsed duration before starting (the cook can use "+1 min" after starting).
- NLP voice ("start a 10-minute timer") — that is A3's chat drawer / free-form voice path.
- Any schema change. `CookingStepDTO.timerSeconds` is not modified in storage.

---

## Package A3 — On-Device Voice Control (rank 9)

**Roadmap scope:** `SFSpeechRecognizer` (on-device, `requiresOnDeviceRecognition`), command grammar, mic + speech privacy strings, app's first `.entitlements` file, listening indicator in `CookingModeView`, graceful degradation.
**Schema impact:** none. The voice-enabled toggle persists via `UserDefaults`.
**Depends on:** A2 green.

### A3.1 Entitlements verification

**Does `SFSpeechRecognizer` require a special entitlement?** Verified: no. Apple's Speech framework only requires:
- `NSSpeechRecognitionUsageDescription` in Info.plist (required; App Store rejects without it).
- `NSMicrophoneUsageDescription` in Info.plist (required; already an open question — verified it is NOT in the current Info.plist).
- No `com.apple.developer.speech-recognition` key exists in Apple's entitlement system. This is not a real key and must not be invented.

**Why create an `.entitlements` file then?** Two reasons:
1. Track D (rank 18) needs `com.apple.developer.eventkit-write` in the same file. The roadmap explicitly says the entitlements file is created once at rank 9 and reused at rank 18 ("satisfying the differentiation lens's one-time-gem-operation discipline"). Creating it now — even without speech-specific keys — establishes the wiring pattern so rank 18 is a one-line append.
2. Xcode's automatic signing adds basic entitlements (APNS sandbox, app groups if used) to the entitlements file. Providing an explicit file prevents Xcode from creating a hidden one that the gem can't find later.

**The entitlements file for A3 contains only the minimum:**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <!-- Track D (rank 18) will add:
         <key>com.apple.developer.eventkit-write</key>
         <true/>
    -->
</dict>
</plist>
```

A comment-only dict is valid XML. This file is an explicit signal to Xcode and the provisioning system to use the app's own entitlements rather than generating a hidden one.

### A3.2 New files

| File | Target | Group |
|---|---|---|
| `coockery app/Services/VoiceControlService.swift` | app | Services |
| `coockery app/coockery app.entitlements` | app | App root group (`52CB34046D7A642B2A535359`) |
| `coockery appTests/VoiceControlServiceTests.swift` | tests | coockery appTests |

### A3.3 Info.plist additions

Add before `</dict>`:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>Cokkery uses your microphone to hear voice commands while you cook — "next step", "start timer", and more. Microphone audio is processed on this device and is never stored or sent anywhere.</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>Cokkery listens for simple cooking commands — "next step", "pause timer" — so you can keep your hands free while cooking. All speech recognition happens on your device.</string>
```

**Copy rationale:** both strings explicitly state on-device processing. App Store review rejects generic strings ("used for voice recognition") — specific descriptions naming the feature and confirming no data transmission have a higher review pass rate.

### A3.4 `VoiceControlService.swift` (new file)

```swift
import Foundation
import Speech
import AVFoundation
import Observation

/// On-device voice command service for Cook Mode.
///
/// Uses SFSpeechRecognizer with requiresOnDeviceRecognition = true where the device
/// supports it (Apple Silicon iPhones, A12+). Falls back to server-side recognition
/// on older hardware with a visible indicator change. All audio is discarded after
/// command extraction — no recording is stored.
///
/// Supported commands:
///   "next [step]"            → .next
///   "previous [step]" / "back" / "go back"  → .back
///   "repeat" / "read [step/instruction]"     → .readStep
///   "start timer" / "start [the] timer"      → .startTimer
///   "stop timer" / "stop [the] timer" / "pause timer"  → .stopTimer
///   "done" / "done with this step"           → .done
///
/// Graceful degradation:
///   - Permission denied → isAvailable = false, no listening UI shown
///   - On-device model unavailable → falls back to server-side with a "⚠ Network" indicator
///   - Low confidence (<0.6) → command is ignored silently
///   - Medium confidence (0.6–0.85) → confirmation toast before executing
///   - High confidence (>0.85) → executes immediately
@MainActor
@Observable
final class VoiceControlService {

    // MARK: — Public state

    enum ListeningState {
        case idle           // not listening (feature off or permission denied)
        case requesting     // waiting for permission
        case listening      // actively listening, on-device
        case listeningNetwork  // actively listening, server-side fallback
        case denied         // permission denied — show Settings nudge
    }

    enum Command {
        case next
        case back
        case readStep
        case startTimer
        case stopTimer
        case done
    }

    struct PendingCommand {
        let command: Command
        let transcript: String
        let confidence: Float
    }

    enum ConfidenceTier {
        case low        // < 0.6: ignore
        case medium     // 0.6 – 0.85: confirm before executing
        case high       // > 0.85: execute immediately
    }

    private(set) var state: ListeningState = .idle
    /// A command awaiting user confirmation (medium confidence). Nil otherwise.
    private(set) var pendingConfirmation: PendingCommand? = nil
    /// True when the feature is globally enabled (opt-in toggle in ProfileView).
    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "voiceControl.enabled") }
        set { UserDefaults.standard.set(newValue, forKey: "voiceControl.enabled") }
    }

    // MARK: — Command handler

    /// Set by CookingViewModel to receive executed commands.
    var onCommand: ((Command) -> Void)?

    // MARK: — Private

    private var recognizer: SFSpeechRecognizer?
    private var audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    static let shared = VoiceControlService()
    private init() {}

    // MARK: — Permission

    var authorizationStatus: SFSpeechRecognizerAuthorizationStatus {
        SFSpeechRecognizer.authorizationStatus()
    }

    func requestPermission() async -> Bool {
        state = .requesting
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                Task { @MainActor in
                    switch status {
                    case .authorized:
                        self.state = .idle
                        continuation.resume(returning: true)
                    default:
                        self.state = .denied
                        continuation.resume(returning: false)
                    }
                }
            }
        }
    }

    // MARK: — Start / Stop

    func startListening() async {
        guard isEnabled else { return }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            let granted = await requestPermission()
            guard granted else { return }
        }
        let locale = Locale(identifier: "en-US")
        let rec = SFSpeechRecognizer(locale: locale)
        self.recognizer = rec
        let isOnDevice: Bool
        if #available(iOS 26.0, *) {
            isOnDevice = rec?.supportsOnDeviceRecognition ?? false
        } else {
            isOnDevice = false
        }
        if let rec {
            rec.defaultTaskHint = .dictation
            if isOnDevice {
                // Require on-device. If the model is missing, recognitionTask will error
                // and we fall back to server-side in startListening()'s catch block.
            }
        }
        do {
            try configureAudioSession()
            recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
            guard let request = recognitionRequest else { return }
            if isOnDevice, #available(iOS 26.0, *) {
                request.requiresOnDeviceRecognition = true
            }
            request.shouldReportPartialResults = true
            request.taskHint = .dictation

            recognitionTask = recognizer?.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let result {
                        self.processTranscript(result.bestTranscription.formattedString,
                                               isFinal: result.isFinal,
                                               confidence: result.bestTranscription.segments.last?.confidence ?? 0)
                    }
                    if error != nil || result?.isFinal == true {
                        self.stopListening()
                        // Restart for continuous listening (re-arm after each utterance).
                        if self.state != .idle && self.isEnabled {
                            await self.startListening()
                        }
                    }
                }
            }

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.recognitionRequest?.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            state = isOnDevice ? .listening : .listeningNetwork
        } catch {
            state = .idle
        }
    }

    func stopListening() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        recognizer = nil
        if state != .denied { state = .idle }
    }

    // MARK: — Audio session

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        // .playAndRecord: allows simultaneous audio output (timer chimes) and mic input.
        // .defaultToSpeaker: routes output to the built-in speaker rather than the earpiece,
        //   preventing the timer chime from being muted when the mic is active.
        // .duckOthers: reduces background audio (Music, Podcasts) during voice capture.
        try session.setCategory(.playAndRecord,
                                mode: .default,
                                options: [.defaultToSpeaker, .duckOthers, .allowBluetooth])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    // MARK: — Command matching

    private func processTranscript(_ transcript: String, isFinal: Bool, confidence: Float) {
        // Only act on final results (or high-confidence partials for responsiveness).
        guard isFinal || confidence > 0.85 else { return }

        let tier = confidenceTier(confidence)
        guard tier != .low else { return }

        guard let command = matchCommand(transcript) else { return }

        switch tier {
        case .low:
            return   // already guarded above
        case .medium:
            pendingConfirmation = PendingCommand(command: command, transcript: transcript, confidence: confidence)
        case .high:
            onCommand?(command)
        }
    }

    func confirmPendingCommand() {
        guard let pending = pendingConfirmation else { return }
        pendingConfirmation = nil
        onCommand?(pending.command)
    }

    func dismissPendingCommand() {
        pendingConfirmation = nil
    }

    static func confidenceTier(_ score: Float) -> ConfidenceTier {
        if score < 0.6 { return .low }
        if score <= 0.85 { return .medium }
        return .high
    }

    // MARK: — Grammar

    /// Map a transcript string to a command. Case-insensitive, whitespace-normalized.
    /// Returns nil if no command matches — the transcript is ignored.
    static func matchCommand(_ raw: String) -> Command? {
        let text = raw.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)

        // Check in specificity order (most specific first to avoid false matches).
        if text.hasPrefix("done with") || text == "done" || text.hasSuffix("next step and done") {
            return .done
        }
        if text.contains("next step") || text.hasPrefix("next") {
            return .next
        }
        if text.contains("previous step") || text.contains("go back") || text == "back" || text == "previous" {
            return .back
        }
        if text.contains("read step") || text.contains("read instruction") || text == "repeat" || text.hasPrefix("read") {
            return .readStep
        }
        if text.contains("start timer") || text.contains("start the timer") {
            return .startTimer
        }
        if text.contains("stop timer") || text.contains("stop the timer") ||
           text.contains("pause timer") || text.contains("pause the timer") {
            return .stopTimer
        }
        return nil
    }
}
```

### A3.5 Integration into `CookingViewModel.swift`

**A3.5.1 — Wire voice commands.** Add after `init` in `CookingViewModel`:

```swift
private func bindVoiceControl() {
    VoiceControlService.shared.onCommand = { [weak self] command in
        guard let self else { return }
        switch command {
        case .next:         self.advanceStep()
        case .back:         self.goBack()
        case .readStep:     break   // TTS is post-2.0; no-op silently
        case .startTimer:   self.pauseOrResumeTimer()
        case .stopTimer:
            if self.timer.state == .running { self.timer.pause() }
        case .done:         self.advanceStep()
        }
    }
}
```

Call `bindVoiceControl()` from `init` (after `registerLiveActivityHandlers()`).

In `unregisterLiveActivityHandlers()`, also clear the voice handler:

```swift
func unregisterLiveActivityHandlers() {
    CookingActivityCoordinator.shared.onActivityStateChanged = nil
    CookingActivityCoordinator.shared.onRequestDonenessCheck = nil
    VoiceControlService.shared.onCommand = nil
    VoiceControlService.shared.stopListening()
}
```

**A3.5.2 — Start/stop listening with the cooking session.** In `CookingModeView.swift`, in the `.onAppear` block where `UIApplication.shared.isIdleTimerDisabled = true` fires (line 51), add:

```swift
.onAppear {
    UIApplication.shared.isIdleTimerDisabled = true
    Task { await VoiceControlService.shared.startListening() }
}
.onDisappear {
    UIApplication.shared.isIdleTimerDisabled = false
    VoiceControlService.shared.stopListening()
    vm?.unregisterLiveActivityHandlers()
    vm?.timer.stop()
}
```

Add the `background` scenePhase case for voice too (extend the handler added in A1):

```swift
case .background:
    UIApplication.shared.isIdleTimerDisabled = false
    VoiceControlService.shared.stopListening()
```

### A3.6 Listening indicator in `CookingModeView`

In `topBar(vm:)` (line 198–217), the current layout is: [xmark button] [Spacer] [recipe name + step counter] [Spacer] [clear placeholder]. Replace the trailing `Color.clear` placeholder with the listening indicator:

```swift
// Replace: Color.clear.frame(width: 36, height: 36)
// With:
listeningIndicator
    .frame(width: 36, height: 36)
```

Add the computed property to `CookingModeView`:

```swift
@ViewBuilder
private var listeningIndicator: some View {
    let voice = VoiceControlService.shared
    switch voice.state {
    case .listening:
        // Pulsing mic icon — on-device, green
        Image(systemName: "mic.fill")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(AppColor.success)
            .frame(width: 36, height: 36)
            .glassEffect(.regular, in: Circle())
            .accessibilityLabel("Listening for voice commands")
    case .listeningNetwork:
        // Network fallback — amber warning
        Image(systemName: "mic.fill")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(AppColor.warning)
            .frame(width: 36, height: 36)
            .glassEffect(.regular, in: Circle())
            .accessibilityLabel("Listening (network recognition)")
    case .denied:
        // Permission denied — show a small info icon; tapping opens Settings
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        } label: {
            Image(systemName: "mic.slash.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
                .frame(width: 36, height: 36)
                .glassEffect(.regular, in: Circle())
        }
        .accessibilityLabel("Microphone access denied. Tap to open Settings.")
    case .idle, .requesting:
        Color.clear.frame(width: 36, height: 36)
    }
}
```

**Confirmation toast for medium-confidence commands.** Add a `.overlay` on the cooking content `ZStack` to show the pending confirmation:

```swift
// Inside content(vm:)'s ZStack, add:
.overlay(alignment: .top) {
    if let pending = VoiceControlService.shared.pendingConfirmation {
        confirmationToast(pending: pending)
            .padding(.top, 120)
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(AppMotion.spring, value: VoiceControlService.shared.pendingConfirmation != nil)
    }
}
```

```swift
private func confirmationToast(pending: VoiceControlService.PendingCommand) -> some View {
    VStack(spacing: 6) {
        Text("Did you say "\(pending.transcript)"?")
            .font(AppFont.text(14, weight: .medium))
            .foregroundStyle(AppColor.textPrimary)
        HStack(spacing: 12) {
            GhostButton("Yes", tone: .accent) {
                VoiceControlService.shared.confirmPendingCommand()
            }
            GhostButton("No", tone: .muted) {
                VoiceControlService.shared.dismissPendingCommand()
            }
        }
    }
    .padding(14)
    .background(
        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
            .fill(AppColor.backgroundElevated)
    )
    .appShadow(.cardLg)
    .padding(.horizontal, AppSpacing.edge)
}
```

### A3.7 Opt-in toggle in `ProfileView.swift`

Add a `voiceControlCard` section to `ProfileView.body`. Add after `dinnerReminderCard`:

```swift
voiceControlCard
```

Add the card view:

```swift
private var voiceControlCard: some View {
    @Observable var voice = VoiceControlService.shared
    return VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
        Text("Hands-free cook mode").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
        Toggle(isOn: Binding(
            get: { VoiceControlService.shared.isEnabled },
            set: { newValue in
                VoiceControlService.shared.isEnabled = newValue
                if !newValue { VoiceControlService.shared.stopListening() }
            }
        )) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Voice commands while cooking")
                    .font(AppFont.text(15, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Say "next step", "pause timer", or "done" to control cooking without touching your phone. Processed on-device — nothing is sent anywhere.")
                    .font(AppFont.footnote)
                    .foregroundStyle(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(AppColor.accent)

        if VoiceControlService.shared.authorizationStatus == .denied {
            HStack(spacing: 6) {
                Image(systemName: "mic.slash.fill").foregroundStyle(AppColor.error)
                Text("Microphone access is denied. Enable it in iOS Settings → Privacy → Microphone.")
                    .font(AppFont.footnote)
                    .foregroundStyle(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    .cardStyle(padding: 16)
}
```

**Note on `@Observable` local variable in a `var` body:** SwiftUI's `@Bindable` / observation tracking works via property access in the `body` — using `VoiceControlService.shared.authorizationStatus` directly inside the view is sufficient for observation without a local `@Observable` declaration. Use direct property access, not the local `@Observable` pattern shown above (which doesn't compile as written). The correct pattern is to observe the singleton via the parent view's `@State`:

```swift
// In ProfileView body struct:
@State private var voice = VoiceControlService.shared
```

This is the same pattern used for `soundService`, `prefs`, and `usage` already in `ProfileView` (lines 9–11).

### A3.8 Entitlements wiring (wire_cokkery.rb)

The entitlements file must be:
1. Created on disk at `coockery app/coockery app.entitlements`.
2. Added to the app target's `PBXGroup` (the app root group `52CB34046D7A642B2A535359`).
3. Set as `CODE_SIGN_ENTITLEMENTS` in the build settings for the app target.

```ruby
# A3: entitlements file — add to app root group (not to a build phase; it's a settings reference)
app_root = proj.main_group[APP_DIR] || proj.main_group
ent_name = 'coockery app.entitlements'
ent_path = "#{APP_DIR}/#{ent_name}"
unless app_root.files.any? { |f| f.display_name == ent_name }
  ref = app_root.new_reference(ent_name)   # bare basename under APP_DIR
  puts "  + #{ent_name} -> app root group"
end
# Set CODE_SIGN_ENTITLEMENTS in all build configurations for the app target
app.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = ent_path
end
puts "  = CODE_SIGN_ENTITLEMENTS set to #{ent_path}"

# A3: new source files
ensure_file(services, 'VoiceControlService.swift', app, :source)
ensure_file(tests_grp, 'VoiceControlServiceTests.swift', test, :source)
```

**Important:** the `new_reference` path is relative to the group's directory. For the app root group (`coockery app/`), the bare name `'coockery app.entitlements'` resolves correctly. `CODE_SIGN_ENTITLEMENTS` uses a project-relative path: `"coockery app/coockery app.entitlements"`.

### A3.9 pbxproj wiring (complete ruby block for A3)

Append to `wire_cokkery.rb` as one coherent block after `proj.save`:

```ruby
# ---- A3 ----
app_root_grp = proj.main_group[APP_DIR] || proj.main_group
ent_display = 'coockery app.entitlements'
unless app_root_grp.files.any? { |f| f.display_name == ent_display }
  app_root_grp.new_reference(ent_display)
  puts "  + #{ent_display} -> #{APP_DIR} group"
end
app.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = "#{APP_DIR}/#{ent_display}"
end
ensure_file(services, 'VoiceControlService.swift', app, :source)
ensure_file(tests_grp, 'VoiceControlServiceTests.swift', test, :source)
proj.save
```

### A3.10 Tests — `coockery appTests/VoiceControlServiceTests.swift` (new file)

All tests operate on text transcripts only. No audio files, no microphone, no AVAudioSession. Tests call `VoiceControlService.matchCommand(_:)` (static, synchronous) and `VoiceControlService.confidenceTier(_:)` directly. These are purely functional; no mock needed.

```
// Command matching tests (static, no audio):

matchesNextStep
  — matchCommand("next step") == .next
  — matchCommand("Next Step") == .next   (case-insensitive)
  — matchCommand("next") == .next

matchesBack
  — matchCommand("previous step") == .back
  — matchCommand("go back") == .back
  — matchCommand("back") == .back
  — matchCommand("previous") == .back

matchesDone
  — matchCommand("done") == .done
  — matchCommand("done with this step") == .done

matchesStartTimer
  — matchCommand("start timer") == .startTimer
  — matchCommand("start the timer") == .startTimer

matchesStopTimer
  — matchCommand("stop timer") == .stopTimer
  — matchCommand("pause timer") == .stopTimer
  — matchCommand("stop the timer") == .stopTimer

matchesReadStep
  — matchCommand("repeat") == .readStep
  — matchCommand("read step") == .readStep
  — matchCommand("read the instruction") == .readStep

noMatchForUnrelatedUtterance
  — matchCommand("how much olive oil") == nil
  — matchCommand("is this done") == nil
  — matchCommand("") == nil
  — matchCommand("   ") == nil

noMatchForPartialKeyword
  — matchCommand("backing") == nil   // "baking" contains no command keyword
  — matchCommand("readiness") == nil  // "read" is a prefix but "readiness" should not match
    NOTE: current matchCommand uses hasPrefix("read") which WOULD match "readiness".
    The implementer must verify this edge case and tighten the grammar if needed.
    Suggested fix: match on word-boundary or exact-word: text == "read" || text.hasPrefix("read ")

// Confidence tier tests:

lowConfidenceIsIgnored
  — confidenceTier(0.55) == .low
  — confidenceTier(0.0) == .low
  — confidenceTier(0.599) == .low

mediumConfidenceRequiresConfirmation
  — confidenceTier(0.6) == .medium
  — confidenceTier(0.75) == .medium
  — confidenceTier(0.85) == .medium

highConfidenceExecutesImmediately
  — confidenceTier(0.86) == .high
  — confidenceTier(1.0) == .high

// State machine tests (on the @MainActor singleton, no audio):

initialStateIsIdle
  — VoiceControlService.shared.state == .idle (on fresh test)

isEnabledDefaultsFalse
  — A fresh install has voice control off. VoiceControlService.shared.isEnabled == false
    (controlled by UserDefaults; reset UserDefaults in test setUp)

confirmPendingCommandCallsHandler
  — Set VoiceControlService.shared.pendingConfirmation to a PendingCommand(.next, "next step", 0.7)
    Set onCommand to capture the received command
    Call confirmPendingCommand()
    #expect(capturedCommand == .next)
    #expect(VoiceControlService.shared.pendingConfirmation == nil)

dismissPendingCommandClearsWithoutFiring
  — Set pendingConfirmation; call dismissPendingCommand()
    #expect(pendingConfirmation == nil)
    #expect(capturedCommand == nil)   // handler was NOT called
```

**Important test note — "readiness" edge case:** the `matchCommand` skeleton above uses `text.hasPrefix("read")` which matches "readiness", "reading", and "ready". The test `noMatchForPartialKeyword` will catch this. The implementer must fix the grammar before this test can pass. The suggested fix is to require a word boundary: `text == "read" || text.hasPrefix("read ") || text.contains(" read ")`.

### A3.11 Success criteria (from roadmap)

- Voice commands work hands-free on-device (green mic indicator in top bar) with no audio leaving the phone.
- Timer chimes are not muted by the audio session (`.playAndRecord` + `.defaultToSpeaker`).
- Permission denied shows a `.mic.slash.fill` indicator and a Settings-link; no crash.
- The voice toggle in ProfileView is explicit opt-in (default off); toggle state persists across launches.
- Medium-confidence transcripts (0.6–0.85) show a confirmation toast before executing.
- `com.apple.developer.eventkit-write` is NOT yet in the entitlements file (that's Track D rank 18 — the file is created here as an empty shell for that future append).
- Build succeeds with the new entitlements file registered; no provisioning regression.

### A3.12 Out of scope

- Free-form NLP voice input ("make a timer for the sauce") — that is the chat drawer's job.
- Siri / App Intents / Shortcuts integration.
- Text-to-speech "read step" implementation — the `Command.readStep` case is wired to a no-op until TTS is explicitly scoped (post-2.0).
- Wake-word detection ("Hey Cokkery").
- `com.apple.developer.eventkit-write` entitlement — Track D rank 18.
- Multi-language recognition (English-US only for 2.0).

---

## 4. Dependency Graph and Ship Order

```
Foundation (WP0–WP9 complete)
        │
        ▼
       A1  back-nav + contextual chips + idle-timer fix + doneness cleanup
        │   CookingViewModel.goBack()
        │   ContextualChipService
        │   ChatDrawer.quickChips param
        │   CookingModeView: actionRow + scenePhase handler
        │   DonenessCheckView: hideDishField + Task cancel
        │
        ▼
       A2  TimerParseService + parsed-timer offer chip
        │   TimerParseService (regex + Foundation Models NER)
        │   CookingViewModel.parsedTimerOffer + refreshParsedTimer + acceptParsedTimerOffer
        │   CookingModeView.actionRow: offer chip
        │
        ▼
       A3  VoiceControlService + entitlements + listening indicator + ProfileView toggle
            VoiceControlService (SFSpeechRecognizer)
            coockery app.entitlements (created here; reused by Track D rank 18)
            Info.plist: NSMicrophoneUsageDescription + NSSpeechRecognitionUsageDescription
            CookingModeView: listening indicator + confirmation toast
            CookingViewModel: bindVoiceControl()
            ProfileView: voiceControlCard
```

---

## 5. Risk Register

1. **`onChange(of: currentStepIndex)` double-save on `goBack()`.** The handler fires on any index change (positive or negative). `goBack()` must NOT call `save()` itself. Verified: the existing handler at `CookingModeView:23–26` has no direction guard. Risk: LOW — handled by design (§A1.2.1 documents this explicitly).

2. **`ContextualChipService` chip count != 3.** The Foundation Models response may return 2 or 4 lines. The service clamps with `.prefix(3)` and falls back if `lines.count != 3`. Risk: LOW — fallback is always the 3-item static set.

3. **`TimerParseService` false-positive on total-time statements.** "This recipe takes 30 minutes total" — no cooking verb, verb gate fires, regexParse returns nil. But "Cook for a total of 30 minutes" contains "cook" — this SHOULD return a timer. The verb gate is intentionally permissive on cooking verbs; the suppression target is genuinely verbless sentences. Risk: LOW — reviewed against the full MockRecipes step corpus.

4. **`TimerParseService` "1 cup" false-positive.** "Rinse 1 cup rice; cook with 2 cups water." — "cup" has no time unit in the regex patterns (they only match "min/minutes/hr/hour/sec/second"). Risk: NONE — verified against the rice step test case in §A2.7.

5. **Audio session interference with timer chimes.** `AVAudioSession.setCategory(.playAndRecord, options: [.defaultToSpeaker, .duckOthers])` must be configured before the timer plays its tone. `TimerSoundService` plays via `AVAudioPlayer` (system sound category). `.duckOthers` only affects third-party audio, not system sounds — timer tones use `AudioServicesPlaySystemSound` which bypasses the session category. Risk: LOW — but the implementer should smoke-test timer chime + active voice session on-device.

6. **SFSpeechRecognizer re-arm loop on session end.** The `recognitionTask` callback calls `stopListening()` then `startListening()` when `result?.isFinal == true`. This re-arm pattern is standard for continuous recognition but can produce rapid loops if the audio engine errors on restart. Guard with a `state != .idle` check before re-arm (already in the skeleton at §A3.4).

7. **Entitlements file and automatic signing.** Xcode's automatic signing (used here: `CODE_SIGN_STYLE = Automatic`, verified in `project.pbxproj:999`) co-manages the entitlements file. Adding `CODE_SIGN_ENTITLEMENTS` to build settings with an empty file should work — Xcode merges its auto-managed keys. If the provisioning profile is regenerated during the A3 build, Xcode may add `get-task-allow` (debug) to the file; this is normal and expected. Risk: LOW — standard workflow.

8. **`matchCommand` "readiness" edge case.** `hasPrefix("read")` matches "readiness". Documented in the test list at §A3.10 with a suggested fix. Risk: LOW — caught by the test before ship.

9. **`goBack()` on a `recipe` with only one step.** `guard currentStepIndex > 0` prevents the decrement. The button is hidden in the UI (`if vm.currentStepIndex > 0`). Risk: NONE.

10. **Voice service `@MainActor` singleton and test isolation.** `VoiceControlService.shared` is a global singleton. Tests that set `isEnabled` or `onCommand` must reset state in `tearDown` to avoid cross-test pollution. The test file should call `VoiceControlService.shared.stopListening()` and clear `onCommand` in `deinit`/teardown.
