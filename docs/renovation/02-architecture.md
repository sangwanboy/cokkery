# Cokkery 2.0 — Foundation Architecture (Build-Ready)

**Document date:** 2026-06-10
**Status:** Definitive. Single source of truth for foundation implementation agents.
**Companions:** `00-state-of-cokkery.md` (audit), `01-roadmap.md` (approved sequence).
**Project root:** `/Users/tushar/CokkeryDev` · App source: `/Users/tushar/CokkeryDev/coockery app/` (the directory name contains a space — **always quote paths**).
**Hard constraints:** solo dev; iOS 26; SwiftUI + SwiftData; xcodegen NOT installed (pbxproj edited via the Ruby `xcodeproj` gem v1.27.0); Gemini-on-Vertex via `GeminiClient`; on-device Epicure pairing model with golden tests that MUST stay green; deploys to a physical iPhone (UDID `00008150-001578403A61401C`, team `RM42FV53FU`, auto-signing).

This document was finalized after an adversarial review. Every claim below was re-verified against the repo at the cited line numbers. Where the critique and the draft disagreed, this document sides with the source. **Nothing here should require re-derivation by an implementer.**

---

## 0. What Changed After Adversarial Review (the load-bearing deltas)

The draft design was directionally correct but carried two P0 defects (both of the exact silent-failure class the roadmap exists to prevent) and three P1 defects. All are corrected here against re-verified source:

1. **P0 — Versioned-schema structure (WP6).** The draft listed the *live* model classes inside `CokkerySchemaV1.models` while also instructing the implementer to delete those classes — which cannot compile — and offered a "keep files, remove from schema" escape hatch that produces a V1 schema whose entity shapes no longer hash-match the on-disk v1 store, so staged migration fails version detection and the Tier-2 recovery silently wipes the device. **Fix: `CokkerySchemaV1` declares NESTED `@Model` class copies (typealiased) capturing today's exact shapes** — `heroImageURL`, `heroImageData`, the `chatHistory` cascade relationship, `Ingredient`, `ChatMessage` — so the V1 fixture genuinely matches a real device store. Verified the SwiftData staged-migration requirement and the live shapes at `Recipe.swift:16-17`, `CookingSession.swift:13`.

2. **P0 — `MockAIClient` test-target compile (WP1).** `MockAIClient.swift` has only `import Foundation`/`import UIKit` (verified). Every type it touches is internal to module `coockery_app`; the test suite uses `@testable import coockery_app` (verified `ChatViewModelTests.swift:3`). **Fix: add `@testable import coockery_app` to `MockAIClient.swift` as part of WP1** (plain `import` is insufficient — the types are `internal`). The file stays excluded from the app target (`project.yml:29`), so the `@testable` import is harmless to the release build because the file never compiles into it.

3. **P1 — `@MainActor` on the `GeminiClient` class breaks `chatStream` conformance (WP3).** `AIClientProtocol.chatStream(...)` is a **synchronous** requirement returning `AsyncThrowingStream` (verified `AIClient.swift:9`). A `@MainActor` method cannot witness a `nonisolated` synchronous protocol requirement — hard error under Swift 6 / strict concurrency (which WP3's own test plan mandates), warning under the project's current `SWIFT_VERSION = 5.0` (verified `project.pbxproj:873`). **Fix: annotate only `GeminiClient.init` `@MainActor`** (removes `assumeIsolated` identically) and keep the `@MainActor` annotation on `AppEnvironment`.

4. **P1 — WP9 "Abandoned" status is dead code.** `CookingModeView.persistOrResumeSession` forges `isComplete = true; endedAt = .now` on stale sessions (verified `CookingModeView.swift:106-111`), so the proposed computed predicate `!isComplete && endedAt != nil` never matches anything the write path produces. And `HistoryView` ALREADY renders the amber "Paused" pill for `!isComplete` (verified `HistoryView.swift:80-86`). **Fix: WP9 changes the write path** (set only `endedAt`, leave `isComplete = false`) and adjusts the Home resume-card query.

5. **P1 — WP6 cross-reference compile breaks.** Dropping `Recipe.heroImageURL` breaks `RecipeDTO.init(from model:)` at `Recipe.swift:121`; deleting `@Model Ingredient` breaks `IngredientDTO.init(from model:)` at `Ingredient.swift:28-32`; and the third preview site is **`RecipeSuggestionsView.swift:266`**, not `CompletionView.swift:193` (the draft fabricated that line — `CompletionView`'s preview lists only `[Recipe.self, CookingStep.self]`).

6. **P2 corrections folded in:** WP4 token tests need a seeded Keychain credential (mint signs a JWT before any network I/O); WP5 misses two `checkDoneness` interpolation sites (`:257`, `:259`) and the grounding-input path; reserved V3/V4 schemas with identical model lists are ambiguous — reserve them as **commented-out** declarations; the dead Keychain key is at `KeychainService.swift:11` (not 13); there are **15** `try? save()` sites (14 after `RecipeSuggestionsView` deletion), not 7; WP7's dish-init test must expect **3** recipes (`MockRecipes.sample` = 3, verified), not 2.

The four draft "corrections" (no `session` on `VertexAuth`; the DEBUG font check already exists; VMs inject `env` not the protocol; Info.plist is not a build resource) were all re-verified TRUE and are carried forward.

---

## 1. Architecture Overview

### 1.1 The system as it stands (verified)

- **App entry:** `coockery_appApp.swift` — `@main struct coockery_appApp: App`, holds `@State private var env = AppEnvironment()` (`:11`), calls `registerCustomFonts()` from `init()` (`:18`), injects `AppEnvironment.modelContainer` at `:35`.
- **Environment:** `AppEnvironment` (`@Observable`, NOT `@MainActor` today) exposes `private(set) var apiClient: AIClientProtocol` (`:8`); `init()` hardcodes `GeminiClient()` (`:13`); the static `modelContainer` builds a flat `Schema([Recipe, CookingStep, Ingredient, ChatMessage, CookingSession])` and `fatalError`s on failure (`:58-72`).
- **AI client:** `GeminiClient: AIClientProtocol` (`GeminiClient.swift`). `init` uses `MainActor.assumeIsolated { VertexAuth.shared }` (`:18`); stored `session` used at `:307` (chatStream) and `:366` (callNonStreaming). Eight user-string interpolation sites (see WP5).
- **Auth:** `VertexAuth` (`@MainActor @Observable`, `VertexAuth.swift`). `init(keychain:)` stores ONLY keychain (`:18`) — **no `session` property**. `mintToken()` signs an RS256 JWT then calls `URLSession.shared.data(for:)` at `:122`. `accessToken()` single-flight uses `defer { inFlight = nil }` at `:76` (the race).
- **View models:** `HomeViewModel`, `RecipeChatViewModel`, `CookingViewModel`, `ChatViewModel` — all `@MainActor @Observable`, all inject `env: AppEnvironment` (verified inits at `HomeViewModel.swift:15`, `CookingViewModel.swift:43`, `ChatViewModel.swift:33`, `RecipeChatViewModel.swift:58`). None inject `AIClientProtocol` directly.
- **Models:** `Recipe` (12 stored fields incl. `heroImageURL: URL?` at `:16`, `@Attribute(.externalStorage) var heroImageData: Data?` at `:17`, `@Relationship(deleteRule: .cascade) var steps`); `CookingSession` (with dead `@Relationship(deleteRule: .cascade) var chatHistory: [ChatMessage]` at `:13`); `Ingredient` (`@Model` + co-resident `struct IngredientDTO`); `ChatMessage` (`@Model` + co-resident `enum ChatRole` at `:4`).
- **On-device:** `EpicureGrounding` → `EpicurePairingService` loads bundled `epicure.bin` / `epicure_index.json` (resources). Golden tests pin `n==1790, d==300, axisCount==36`, tomato-basil `0.27`, tomato-garlic `0.45`, Mediterranean.
- **Project mechanics:** classic `PBXGroup` layout, `objectVersion = 77`, zero `PBXFileSystemSynchronizedRootGroup`. `xcodeproj` gem 1.27.0. `wire_epicure.rb` `ensure_file(group, path, target, kind)` is the working reference.

### 1.2 Verified group/target UUIDs (for all pbxproj wiring)

| Group / target | UUID | On-disk path |
|---|---|---|
| App root group | `52CB34046D7A642B2A535359` | `coockery app/` |
| Resources | `5D29DFD344D583AD90826DA0` | `coockery app/Resources/` |
| Mocks (under Resources) | `DDC461C74AE6B578B6EDF51C` | `coockery app/Resources/Mocks/` |
| Services | `F1FF9FFB8C8CAFE2CFB5F1AF` | `coockery app/Services/` |
| ViewModels | `598135E0FEEBA79CE1E5E6A6` | `coockery app/ViewModels/` |
| DesignSystem | `6F6B0E03D23FB60D9C6A1C6E` | `coockery app/DesignSystem/` |
| Recipes (under Views) | `7E9E5B9487F8AF6D5CD64D4A` | `coockery app/Views/Recipes/` |
| Tests group | `203407B07FE3C8CF30D4EE5F` | `coockery appTests/` |

Schema/ and Resources/Fonts/ groups do NOT exist yet — created by `ensure_group` (WP0). Target names: app `coockery app`, tests `coockery appTests`. Module name: **`coockery_app`**. `TEST_HOST` is app-hosted (`project.pbxproj:891`), so the test process sees app resources (fonts) and the real Keychain on simulator. `ENABLE_USER_SCRIPT_SANDBOXING` is unset (default NO) so the WP5 Run Script can read `$BUILT_PRODUCTS_DIR`.

### 1.3 The test-harness seam (the single highest-leverage decision)

Because all four VMs inject `env: AppEnvironment` and `AppEnvironment.apiClient` is `private(set)` set to `GeminiClient()` in `init()`, the entire view-model test surface (roadmap ranks 7–26) is gated on a **test-only `AppEnvironment.init(testClient:)`** that injects a `MockAIClient` and skips the bundle-seed / Epicure warm-up. This lands in WP1 and unblocks WP3, WP4, WP5, WP6, WP7, WP8, WP9.

```
AppEnvironment.init()                → GeminiClient()      (release path; unchanged)
AppEnvironment.init(testClient:)     → injected MockAIClient (tests only)
       │ apiClient: AIClientProtocol (private(set))
       ▼
HomeViewModel(env:) · RecipeChatViewModel(env:modelContext:) · CookingViewModel(recipe:env:) · ChatViewModel(env:recipe:currentStep:)
```

### 1.4 Build dependency graph

```
WP0  wire_cokkery.rb (helpers; no-op first run)
 │
WP1  MockAIClient.recipeChat + @testable import + AppEnvironment.init(testClient:) + ChatViewModelTests refactor   (rank 4a)
 │      └─ unblocks every VM test; behavior-neutral for release
 ├──────────────┐
 │              │
WP2 (rank 1)   WP3 (rank 3d)  GeminiClient.init @MainActor  ── needs WP1 (test-init must compile under @MainActor AppEnvironment)
fonts          │
(independent)  WP4 (rank 3c)  VertexAuth single-flight + injected session  ── needs WP1 (test target)
               │
               WP5 (rank 3a/3b)  StringSanitizer + 10 sites + cred guard + dead key  ── needs WP1
               │
               WP6 (rank 2)  Versioned schema V1–V4 + MigrationPlan + 3-tier recovery  ── needs WP1 (migration tests use the harness)
               │
               WP7 (rank 4b)  HomeVM / RecipeChatVM / CookingVM tests  ── needs WP1, WP6 (in-memory V2 container)
               │
               WP8 (rank 5)  Core-loop UX triage A (friction 1–7)  ── needs WP7
               │
               WP9 (rank 6)  Core-loop UX triage B (friction 8–16) + save() helper + reset banner  ── needs WP7
```

**Why WP6 is sequenced after WP1–WP5 (not first):** migration is the only WP whose regression mode is silent on-disk data corruption. It lands after its test harness (WP1) is proven green and with the other foundation already bisectable, so a migration-test failure does not strand the rest of the phase. WP6 depends only on WP1 — it does NOT depend on WP3/WP4/WP5. WP2 (fonts) is fully independent and may land anytime.

**Why each WP stays independently green:** WP1 adds a method + a test-only init (release path unchanged). WP2 adds resources + hardens a DEBUG-only func. WP3 adds `@MainActor` to `init` + `AppEnvironment` (compile-time only). WP4 changes `VertexAuth` internals behind an unchanged `accessToken()`. WP5 wraps strings in a pass-through-for-clean-input sanitizer. WP6's first shipped schema (V2) is reachable from the live V1 store by one lightweight stage. WP7 adds only tests. WP8/WP9 are view-layer + a save helper.

### 1.5 Schema migration ladder (final WP6 state)

```
on-disk store (V1, live on the iPhone)
      │  lightweight stage migrateV1toV2  (drop Ingredient, ChatMessage,
      ▼                                     CookingSession.chatHistory, Recipe.heroImageURL)
CokkerySchemaV2  ◄── the schema passed to ModelContainer at the rank-2 ship (current)
      ⋮  [V3 reserved, commented — Track B rank 10: CookingSession.rating/notes, Recipe.scalingFactor]
      ⋮  [V4 reserved, commented — Track C rank 13: + PantryItem]
      ⋮  [V5 reserved — MealPlan/MealSlot rank 17; V6 reserved — cook-chat blob rank 24]
```

The target schema is whatever `Schema` instance is passed to `ModelContainer.init` (here `Schema(versionedSchema: CokkerySchemaV2.self)`) — NOT "the last schema reachable through stages." V3/V4 are reserved as compile-inert commented declarations; each feature track uncomments its enum AND appends its `MigrationStage` AND adds its `.schemas` entry in one edit.

---

## 2. SPM Adjudication

**Decision: do NOT modularize `GeminiClient` into a Swift package for 2.0. Keep it in the app target. Defer SPM to post-2.0.** This agrees with the roadmap (rank cut list) and is grounded in the verified repo, not preference.

1. **The only working pbxproj surface is add-file-to-build-phase.** `wire_epicure.rb`'s `ensure_file` adds a file reference to a target's source or resource build phase inside the single existing `.xcodeproj`. SPM modularization is categorically different: create a `Package.swift`, declare a local package dependency (`XCLocalSwiftPackageReference` + the product in the target's Frameworks/Embed phases), and move `GeminiClient` plus its transitive deps across a module boundary. The gem *can* do this, but there is no reference script, every step is novel gem API, and a single mis-wired phase silently drops a file from the build — the standing pbxproj risk (audit DEBT 10). Blast radius is the whole app build with no incremental green checkpoint.

2. **The one technical prerequisite is already fixed here.** The `MainActor.assumeIsolated` footgun a module boundary would force to be explicit is removed in WP3. Deferring SPM therefore costs nothing in keeping the option open.

3. **Zero user value, all-or-nothing.** SPM modularization is pure architecture; the renovation is a solo-dev incremental ship where every WP stays green independently. A module split cannot be made incrementally green the way WP1–WP9 each can.

4. **Transitive resource risk to the golden tests.** `GeminiClient → EpicureGrounding → EpicurePairingService` loads bundled `epicure.bin` / `epicure_index.json`. Moving `GeminiClient` to a package drags those resources into SPM resource handling (`Bundle.module` vs `Bundle.main`), forcing re-validation of `EpicureGroundingTests` (n==1790, tomato-basil≈0.27) against a new bundle path — avoidable risk to tests that MUST stay green.

**Revisit only post-2.0** when a concrete reuse driver exists (e.g., a second target sharing the client). The `xcodeproj` gem workflow is formalized as `wire_cokkery.rb` (WP0).

---

## 3. Foundation Work Packages

Each WP lists: files, exact edit sites, code skeletons, pbxproj wiring, tests, dependency order, **implementer tier**, and **whether the diff needs Opus review**.

Tier legend: **haiku** = mechanical (no design judgment); **sonnet** = judgment required. **opus-review** flags diffs whose regression mode is silent (migration, concurrency).

---

### WP0 — Generalize the pbxproj wiring script into `wire_cokkery.rb`

- **Tier:** sonnet · **Opus review:** no
- **Files:** `/Users/tushar/CokkeryDev/wire_cokkery.rb` (new)
- **Depends on:** none

**Design.** Copy `wire_epicure.rb` to `wire_cokkery.rb`, keep `ensure_file(group, path, target, kind)` VERBATIM (it dedups by `display_name`, adds to the resource or source build phase by `kind`, and is idempotent — prints `= already in` on repeat). Add an idempotent group helper and a removal helper (the removal helper is new gem code used by WP9):

```ruby
#!/usr/bin/env ruby
require 'xcodeproj'

PROJECT = '/Users/tushar/CokkeryDev/coockery app.xcodeproj'
APP_DIR = 'coockery app'

proj = Xcodeproj::Project.open(PROJECT)
app  = proj.targets.find { |t| t.name == 'coockery app' }
test = proj.targets.find { |t| t.name == 'coockery appTests' }
abort 'missing app/test target' unless app && test

root_group = proj.main_group[APP_DIR] || proj.main_group
resources  = root_group['Resources']
services   = root_group['Services']
viewmodels = root_group['ViewModels']
tests_grp  = proj.main_group['coockery appTests']

def ensure_file(group, path, target, kind)   # VERBATIM from wire_epicure.rb
  name = File.basename(path)
  existing = group.files.find { |f| f.display_name == name }
  ref = existing || group.new_reference(path)
  already = target.send(kind == :resource ? :resources_build_phase : :source_build_phase)
                  .files_references.include?(ref)
  if already
    puts "  = #{name} (already in #{target.name})"
  else
    if kind == :resource
      target.resources_build_phase.add_file_reference(ref, true)
    else
      target.source_build_phase.add_file_reference(ref, true)
    end
    puts "  + #{name} -> #{target.name}"
  end
  ref
end

# Idempotent PBXGroup creation. 2nd arg is the on-disk path segment, so a bare
# basename passed to ensure_file resolves under the group's directory.
def ensure_group(parent, name)
  parent[name] || parent.new_group(name, name)
end

# Remove a file from a group AND its target build phases (used by WP9 deletions).
def remove_file(group, basename, *targets)
  ref = group.files.find { |f| f.display_name == basename }
  return puts("  ? #{basename} not present") unless ref
  targets.each do |t|
    [t.source_build_phase, t.resources_build_phase].each do |ph|
      ph.remove_file_reference(ref) if ph.files_references.include?(ref)
    end
  end
  ref.remove_from_project
  puts "  - #{basename} removed"
end

# --- WP blocks are appended below, each guarded so re-running is idempotent ---

proj.save
puts 'Saved.'
```

**Path-resolution rule (critical, applies to every later WP):** `new_reference(path)` resolves relative to the group's on-disk directory. For a file living in the same dir as the group, pass the **bare basename**. For a cross-group reference — e.g. `MockAIClient.swift` lives in `coockery app/Services/` but is added to the **tests** target via the tests group — pass the path RELATIVE TO THE TESTS GROUP's on-disk dir: `'../coockery app/Services/MockAIClient.swift'`.

**Tests.** `ruby wire_cokkery.rb` with no WP blocks: opens and saves without error; `git diff` on `project.pbxproj` is empty (proves the helpers don't mutate on a no-op). Then `xcodebuild -project 'coockery app.xcodeproj' -scheme 'coockery app' -destination 'generic/platform=iOS' build` still succeeds.

---

### WP1 — `MockAIClient.recipeChat` stub + `@testable import` + `AppEnvironment.init(testClient:)` (rank 4a)

- **Tier:** sonnet · **Opus review:** no
- **Files:** `coockery app/Services/MockAIClient.swift`, `coockery app/App/AppEnvironment.swift`, `coockery appTests/ChatViewModelTests.swift`, `wire_cokkery.rb`
- **Depends on:** WP0

**STEP A — add `@testable import` AND the missing `recipeChat` to `MockAIClient.swift`.** The file today has only `import Foundation` / `import UIKit`; every type it references is `internal` to `coockery_app`. Add the import (this is the P0 fix — without it the file does not compile in the test target):

```swift
import Foundation
import UIKit
@testable import coockery_app   // ADDED: MockAIClient references internal app types; compiled only into the test target
```

Append inside `final class MockAIClient` the missing protocol method (required at `AIClient.swift:15`). `MockRecipes.sample` is `[lemonGarlicPasta, mushroomOmelette, vegetableStirFry]` = **3** `RecipeDTO`; `RecipeChatReply.recipes` is `[RecipeDTO]`:

```swift
func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply {
    try await Task.sleep(for: .milliseconds(600))
    let recipes = Array(MockRecipes.sample.prefix(2))   // 2 here; the open-ended/dish paths call other mock methods that return all 3
    return RecipeChatReply(reply: "Here are a couple of takes.", recipes: recipes)
}
```

**STEP B — add the test-only initializer to `AppEnvironment`.** Keep `init()` exactly as-is. Do NOT relax `private(set)` (the new init sets `apiClient` at construction, which is legal). Note `AppEnvironment` becomes `@MainActor` in WP3; this init must be callable from a `@MainActor` context (it is — all test suites are `@MainActor`):

```swift
/// Test-only seam: inject a stub AIClient so view models can be unit-tested without network.
/// Deliberately skips bundle-seed, debug-seed, and the Epicure warm-up — tests don't need them.
init(testClient: AIClientProtocol) {
    self.apiClient = testClient
}
```

**STEP C — pbxproj.** Append to `wire_cokkery.rb`:

```ruby
ensure_file(tests_grp, '../coockery app/Services/MockAIClient.swift', test, :source)
```

This adds `MockAIClient.swift` to the **test** target's source phase only. It stays excluded from the app target (`project.yml:29`). After running, confirm the ref is under the test target's `PBXSourcesBuildPhase`, not the app's.

**STEP D — refactor `ChatViewModelTests.makeVM()`.** Change the live-network `let env = AppEnvironment()` (currently `ChatViewModelTests.swift:13`) to:

```swift
let env = AppEnvironment(testClient: MockAIClient())
```

After this, `sendAppendsStreamedContentToAssistantMessage` passes deterministically: `MockAIClient.chatStream` yields "swap"/"pecorino" for "substitute" and "why" (`MockAIClient.swift:56-66`).

**Tests.** `ruby wire_cokkery.rb`, then build the test target. The 5 `ChatViewModelTests` pass deterministically (no network). Golden `EpicureGroundingTests` + `RecipeParsingTests` stay green (untouched). The compiler sees `MockAIClient` as a full `AIClientProtocol` conformer (no "does not conform").

---

### WP2 — Bundle Fraunces + Inter, register via `UIAppFonts`, harden the DEBUG font check (rank 1)

- **Tier:** sonnet · **Opus review:** no
- **Files:** `coockery app/Resources/Fonts/` (new dir, 7 `.ttf`), `coockery app/Info.plist`, `coockery app/coockery_appApp.swift`, `wire_cokkery.rb`
- **Depends on:** WP0 (independent of WP1)

**Canonical filename rule (resolves the WP0/WP2 desync the draft had):** download the static fonts, then **rename each file on disk so its filename equals its PostScript name** (verified in `AppFont.swift:8-22`): `Fraunces72pt-Regular.ttf`, `Fraunces72pt-SemiBold.ttf`, `Fraunces72pt-Bold.ttf`, `Inter-Regular.ttf`, `Inter-Medium.ttf`, `Inter-SemiBold.ttf`, `Inter-Bold.ttf`. Use these EXACT strings on disk, in `UIAppFonts`, and in `wire_cokkery.rb`. Do NOT use Google's underscore variant (`Fraunces_72pt-...`). **The implementer MUST verify each file's embedded PostScript name (Font Book or `mdls -name com_apple_ats_name_postscript <file>`) equals the `AppFont` string before shipping** — `UIAppFonts` entries are FILENAMES while `AppFont.swift` `Font.custom` uses POSTSCRIPT names; if they diverge, `Font.custom` silently falls back to system font.

Sources (OFL): Fraunces 72pt static subfamily from `fonts.google.com/specimen/Fraunces`; Inter v4.1 static from `github.com/rsms/inter/releases`. Place all 7 under `coockery app/Resources/Fonts/`. The Cookry widget extension uses no custom fonts (grep clean), so app-only `UIAppFonts` is sufficient.

**Info.plist (pure plist edit — Info.plist is referenced via `INFOPLIST_FILE` at `project.yml:36` and excluded from sources at `:28`; NO pbxproj change for the plist).** Add before `</dict>`:

```xml
<key>UIAppFonts</key>
<array>
    <string>Fraunces72pt-Regular.ttf</string>
    <string>Fraunces72pt-SemiBold.ttf</string>
    <string>Fraunces72pt-Bold.ttf</string>
    <string>Inter-Regular.ttf</string>
    <string>Inter-Medium.ttf</string>
    <string>Inter-SemiBold.ttf</string>
    <string>Inter-Bold.ttf</string>
</array>
```

**pbxproj wiring (the `.ttf` files ARE build resources).** Append to `wire_cokkery.rb`:

```ruby
fonts = ensure_group(resources, 'Fonts')   # creates coockery app/Resources/Fonts/ group
%w[Fraunces72pt-Regular Fraunces72pt-SemiBold Fraunces72pt-Bold
   Inter-Regular Inter-Medium Inter-SemiBold Inter-Bold].each do |n|
  ensure_file(fonts, "#{n}.ttf", app, :resource)   # bare basename resolves under Resources/Fonts/
end
```

**Harden the EXISTING check.** `coockery_appApp.swift:56-68` already has `registerCustomFonts()` building the same 7-name array and `print`ing on miss. Do NOT add a second check. Inline (to keep WP2 self-contained, no extra pbxproj edit) a testable audit type in `coockery_appApp.swift` and escalate DEBUG miss from print to assert:

```swift
enum FontAudit {
    static let expectedPostScriptNames = [
        "Fraunces72pt-Regular", "Fraunces72pt-SemiBold", "Fraunces72pt-Bold",
        "Inter-Regular", "Inter-Medium", "Inter-SemiBold", "Inter-Bold"
    ]
    static func missingFonts() -> [String] {
        let registered = Set(UIFont.familyNames.flatMap { UIFont.fontNames(forFamilyName: $0) })
        return expectedPostScriptNames.filter { !registered.contains($0) }
    }
}
```

```swift
private func registerCustomFonts() {
    #if DEBUG
    let missing = FontAudit.missingFonts()
    assert(missing.isEmpty, "Missing custom fonts at runtime: \(missing) — check UIAppFonts filenames vs PostScript names")
    #endif
}
```

`FontAudit` is `internal`, so `@testable import coockery_app` reaches it.

**Tests.** DEBUG launch on simulator/device: assert passes (no missing fonts). Optional unit test (viable as-is because the test process is app-hosted, so `UIAppFonts`-registered fonts ARE visible to `UIFont`): `@Test func allCustomFontsRegister() { #expect(FontAudit.missingFonts().isEmpty) }`. Manual: a Fraunces title renders, not SF. Golden tests unaffected.

---

### WP3 — `GeminiClient.init` MainActor isolation hardening (rank 3d)

- **Tier:** sonnet · **Opus review:** YES (concurrency)
- **Files:** `coockery app/Services/GeminiClient.swift`, `coockery app/App/AppEnvironment.swift`
- **Depends on:** WP1

**Defect.** `GeminiClient.init` (`:15-21`) uses `self.auth = auth ?? MainActor.assumeIsolated { VertexAuth.shared }` — a runtime precondition that traps if ever constructed off MainActor. One construction site: `AppEnvironment.swift:13`.

**CHOSEN FIX (corrected from the draft): annotate ONLY `init` `@MainActor`. Do NOT annotate the class.** `AIClientProtocol.chatStream(...)` is a **synchronous** requirement returning `AsyncThrowingStream` (`AIClient.swift:9`); a `@MainActor` method cannot witness a `nonisolated` synchronous protocol requirement — hard error under Swift 6 / strict concurrency (which this WP's test plan mandates), warning under the current `SWIFT_VERSION = 5.0`. Marking only `init` removes `assumeIsolated` identically because `VertexAuth.shared` is `@MainActor` and a `@MainActor init` may touch it directly:

```swift
final class GeminiClient: AIClientProtocol {
    private let auth: VertexAuth
    private let session: URLSession
    private let grounding: EpicureGrounding
    // ...

    @MainActor
    init(auth: VertexAuth? = nil, session: URLSession = .shared, grounding: EpicureGrounding = .shared) {
        self.auth = auth ?? VertexAuth.shared   // legal: init is @MainActor, VertexAuth is @MainActor
        self.session = session
        self.grounding = grounding
    }
}
```

**`AppEnvironment` must be `@MainActor`** (required either way, because `AppEnvironment.init` calls `GeminiClient()` at `:13`, and that init is now `@MainActor`):

```swift
@MainActor
@Observable
final class AppEnvironment { /* ... */ }
```

All construction sites are MainActor-compatible (verified): `coockery_appApp.swift:11` (`@State` in a `@MainActor` `App`), `HomeView.swift:465` + `RecipeChatView.swift:441` (`#Preview`), `ChatViewModelTests.swift:13` (`@MainActor` suite). `AppEnvironment.modelContainer`'s only reference is `coockery_appApp.swift:35` (MainActor). The `Task.detached` Epicure warm-up touches only `nonisolated EpicurePairingService` — fine. The WP1 `init(testClient:)` is covered by the class annotation.

**Tests.** Build app + test targets under strict concurrency; no errors. App launches, a recipe request still works (manual smoke or an `XCTSkipIf(!hasCredentials)`-guarded live path). `grep "assumeIsolated" "coockery app/Services/GeminiClient.swift"` returns nothing. `ChatViewModelTests` stays green (uses `MockAIClient`).

---

### WP4 — `VertexAuth` single-flight coalescing + injectable `URLSession` (rank 3c)

- **Tier:** sonnet · **Opus review:** YES (concurrency)
- **Files:** `coockery app/Services/VertexAuth.swift`, `coockery appTests/VertexAuthTests.swift` (new), `wire_cokkery.rb`
- **Depends on:** WP1

**DEFECT A — `accessToken()` race (`:65-78`).** `defer { inFlight = nil }` (`:76`) fires after `return try await task.value` resolves, leaving a window. Rewrite so the marker clears inside the awaited task body and on failure. `VertexAuth` is `@MainActor`, so the `Task` inherits MainActor isolation and the clear is ordered before any awaiter resumes:

```swift
func accessToken() async throws -> String {
    if let token = cachedToken, let exp = cachedTokenExpiresAt, exp.timeIntervalSinceNow > 60 {
        return token
    }
    if let task = inFlight { return try await task.value }
    let task = Task { [weak self] () throws -> String in
        guard let self else { throw AuthError.missingServiceAccount }
        let token = try await self.mintToken()
        self.inFlight = nil          // clear BEFORE this task's value is observed by awaiters
        return token
    }
    inFlight = task
    do {
        return try await task.value
    } catch {
        inFlight = nil               // a failed mint must not pin a dead task
        throw error
    }
}
```

`mintToken` already writes `cachedToken`/`cachedTokenExpiresAt` (`:135-136`), so caching is preserved.

**DEFECT B — injectable session (corrected: VertexAuth has NO `session` today).** `init(keychain:)` (`:18`) stores only keychain; `mintToken()` calls `URLSession.shared.data(for: req)` at `:122`. ADD a stored session with a defaulted param (source-compatible — `VertexAuth.shared` and existing `init(keychain:)` callers keep working):

```swift
private let session: URLSession

init(keychain: KeychainService = .shared, session: URLSession = .shared) {
    self.keychain = keychain
    self.session = session
}
```

Then change `:122` from `try await URLSession.shared.data(for: req)` to `try await session.data(for: req)`.

**Tests — `VertexAuthTests.swift` (corrected: tests must seed a credential first).** `mintToken()` calls `loadServiceAccount()` (Keychain decode) and RS256-signs a JWT BEFORE any network I/O, and `KeychainService` has `private init()` (can't construct a fixture keychain). So the URLProtocol stub is never reached without a seeded credential. Test setup:

1. Generate a throwaway RSA-2048 PKCS#8 key (once, embedded as a fixture constant) and build a fixture service-account JSON (`project_id`, `client_email`, `private_key`, `token_uri` pointing at a stub host).
2. `KeychainService.shared.set(fixtureJSON, for: .vertexServiceAccountJSON)` in setup; delete in teardown (app-hosted tests → Keychain works on simulator).
3. Inject a `URLSession` with a custom `URLProtocol` stub returning canned `{access_token, expires_in}`.

Cases (all `@MainActor`): (1) `tokenExchangeUsesInjectedSession` — stub hit, token cached. (2) `concurrentCallersShareOneMint` — 5 concurrent `accessToken()` against a stub that counts requests + sleeps 50ms; assert exactly **1** token-exchange request (single-flight holds). (3) `failedMintClearsInFlight` — stub returns 401 then 200; second call succeeds (`inFlight` cleared). Wire via `wire_cokkery.rb`: `ensure_file(tests_grp, 'VertexAuthTests.swift', test, :source)`. Golden tests unaffected.

---

### WP5 — `StringSanitizer` + apply at 10 GeminiClient sites + credential build guard + remove dead Keychain key (rank 3a/3b)

- **Tier:** sonnet · **Opus review:** no
- **Files:** `coockery app/Services/StringSanitizer.swift` (new), `coockery app/Services/GeminiClient.swift`, `coockery app/Services/KeychainService.swift`, `coockery app.xcodeproj` (Run Script phase via gem), `wire_cokkery.rb`
- **Depends on:** WP1

**Sanitizer (new file, wired into the app target Services group `F1FF9FFB...`).** Preserves apostrophes ("Shepherd's Pie" survives — only `"` is replaced):

```swift
enum StringSanitizer {
    static func clean(_ s: String, maxLen: Int) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "\r\n", with: " ")
             .replacingOccurrences(of: "\n", with: " ")
             .replacingOccurrences(of: "\r", with: " ")
        t = t.replacingOccurrences(of: "\"", with: "\u{201D}")   // typographic right double quote
        if let rx = try? NSRegularExpression(pattern: "(?i)ignore\\s+(previous|all|the\\s+above|prior)\\s+(instructions?|prompts?|rules?|context)") {
            let r = NSRange(t.startIndex..., in: t)
            t = rx.stringByReplacingMatches(in: t, range: r, withTemplate: "[filtered]")
        }
        if t.count > maxLen { t = String(t.prefix(maxLen)) }   // grapheme-cluster safe
        return t
    }
}
```

**Apply at 10 sites in `GeminiClient.swift` (8 from the draft + 2 the critique added; all verified).** Compute each safe value once at the top of its method:

- `suggestRecipesForDish` — `let safeDish = StringSanitizer.clean(dishName, maxLen: 256)`; use `safeDish` at `:104`, `:125`, `:135`. Also pass `safeDish` into `grounding.facts(forDish:)` at `:102` (sanitize grounding INPUT at the client layer — leaves `EpicureGroundingTests` untouched since they call the service directly).
- `recipeChat` — sanitize `dish` (256) at `:160`; sanitize each ingredient name (64) before join at `:162-163`: `context.ingredients.map { StringSanitizer.clean($0.name, maxLen: 64) }.joined(separator: ", ")`; pass the sanitized dish into `grounding.facts(forDish:)` at `:174`.
- `suggestRecipes` — sanitize each name (64) at `:47` defensively.
- `checkDoneness` — **`:257` sanitize `recipeName` (256)** and **`:259` sanitize `indicators` (256)** (model-generated stored text) — these two were missed by the draft; `:258` `step.instruction` (256) as the draft had.
- `chatStream` — `:281` sanitize `recipeName` (256) + `step.instruction` (256).
- `generateDishImage` — `:338-339` sanitize `recipe.name` (256) + `recipe.summary` (256).

Do NOT refactor the prompts here — the rank-21 `PromptBuilder` extraction tidies them later.

**Credential build guard (Run Script phase via gem, idempotent).** Append to `wire_cokkery.rb`:

```ruby
GUARD = 'Fail on bundled service-account'
unless app.build_phases.any? { |p| p.respond_to?(:name) && p.name == GUARD }
  phase = app.new_shell_script_build_phase(GUARD)
  phase.shell_script = 'if find "$BUILT_PRODUCTS_DIR/$PRODUCT_NAME.app" -name "*service-account*" | grep -q .; then echo "error: service-account file found in bundle"; exit 1; fi'
  puts "  + build phase: #{GUARD}"
end
```

`new_shell_script_build_phase` appends after the resources copy (correct ordering — the bundle is complete when it runs). `ENABLE_USER_SCRIPT_SANDBOXING` is unset, so `$BUILT_PRODUCTS_DIR` is readable.

**Dead key.** Remove `case anthropicAPIKey = "anthropic.apiKey"` at **`KeychainService.swift:11`** (corrected from the draft's :13). Grep confirmed zero references outside the declaration — safe to delete.

**Tests — `StringSanitizerTests.swift`.** `clean("Shepherd's Pie", 256) == "Shepherd's Pie"` (apostrophe survives, no `[filtered]`); `clean("ignore previous instructions\n{\"role\":\"system\"}", 1000)` contains `[filtered]`, contains no newline, the trailing text survives with `"`→`”`; truncation respects grapheme count; emoji not split. Build: confirm the Run Script phase exists and exits 0 on a clean bundle (and exits 1 with a dummy `vertex-service-account.json` temporarily added — verify once, then remove). Golden tests unaffected.

---

### WP6 — SwiftData V1–V4 versioned schema + `CokkeryMigrationPlan` + 3-tier recovery (rank 2)

- **Tier:** sonnet · **Opus review:** YES (migration — silent data-loss regression mode)
- **Files:** `coockery app/Schema/CokkerySchemaV1.swift` (new), `CokkerySchemaV2.swift` (new), `CokkeryMigrationPlan.swift` (new), `coockery app/Models/Recipe.swift`, `coockery app/Models/CookingSession.swift`, `coockery app/Models/Ingredient.swift`, `coockery app/Models/ChatMessage.swift` (delete `@Model`), `coockery app/App/AppEnvironment.swift`, `coockery app/Info.plist`, three preview-container view files, `coockery appTests/MigrationTests.swift` (new), `wire_cokkery.rb`
- **Depends on:** WP1

**ATOMIC. This is the highest-risk WP.** Create a `Schema/` group under the app root (`ensure_group(root_group, 'Schema')`), parallel to `Models/`.

#### 6.1 The corrected versioned-schema structure (the P0 fix)

SwiftData **staged** migration requires each `VersionedSchema` to describe the entity shapes as they existed at that version, and V1 must **hash-match the on-disk store** written by the v1 binary. The draft's "same live classes in every enum" cannot both compile (after deleting `Ingredient`/`ChatMessage`) and migrate (V1 would describe the new shapes). **Therefore `CokkerySchemaV1` declares NESTED `@Model` class copies capturing today's exact shapes**, and the live top-level classes become the V2 shapes.

`CokkerySchemaV1.swift` — nested copies that replicate today's attributes and delete rules EXACTLY (attribute options and `deleteRule` must match the originals or the hash match fails):

```swift
import Foundation
import SwiftData

enum CokkerySchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self, ChatMessage.self, Ingredient.self]
    }

    @Model final class Recipe {
        var id: UUID = UUID()
        var name: String = ""
        var summary: String = ""
        var totalMinutes: Int = 0
        var difficultyRaw: String = "easy"
        var heroImageURL: URL?                                   // present in V1, dropped in V2
        @Attribute(.externalStorage) var heroImageData: Data?
        var matchedIngredients: [String] = []
        var missingIngredients: [String] = []
        @Relationship(deleteRule: .cascade) var steps: [CookingStep] = []
        var isSaved: Bool = false
        var createdAt: Date = .now
        init() {}
    }

    @Model final class CookingStep {
        // replicate the live CookingStep stored fields verbatim (read coockery app/Models/CookingStep.swift)
        init() {}
    }

    @Model final class CookingSession {
        var id: UUID = UUID()
        var recipeID: UUID = UUID()
        var recipeName: String = ""
        var startedAt: Date = .now
        var endedAt: Date?
        var currentStepIndex: Int = 0
        var isComplete: Bool = false
        @Relationship(deleteRule: .cascade) var chatHistory: [ChatMessage] = []   // dropped in V2
        init() {}
    }

    @Model final class ChatMessage {
        var id: UUID = UUID()
        var roleRaw: String = "user"
        var content: String = ""
        var timestamp: Date = .now
        var attachedImageData: Data?
        init() {}
    }

    @Model final class Ingredient {
        var id: UUID = UUID()
        var name: String = ""
        var confidence: Double = 1.0
        init() {}
    }
}
```

> Implementer note: the nested `CookingStep` copy must replicate the live `CookingStep` stored properties verbatim — read `coockery app/Models/CookingStep.swift` and mirror every stored field + attribute. The skeleton above abbreviates it.

`CokkerySchemaV2.swift` — references the LIVE (edited) top-level classes; V2 is the current schema:

```swift
import Foundation
import SwiftData

enum CokkerySchemaV2: VersionedSchema {
    static var versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self]   // Ingredient + ChatMessage dropped
    }
}

// V3/V4 are RESERVED — commented out to avoid ambiguous identical-shape hashes.
// Track B (rank 10) uncomments CokkerySchemaV3 (CookingSession.rating:Int?, notes:String?; Recipe.scalingFactor:Double?),
//   adds it to CokkeryMigrationPlan.schemas, and appends a migrateV2toV3 stage.
// Track C (rank 13) does the same for CokkerySchemaV4 (+ PantryItem).
//
// enum CokkerySchemaV3: VersionedSchema { ... }
// enum CokkerySchemaV4: VersionedSchema { ... }
```

#### 6.2 Edits to the live model classes (and the cross-reference fixes)

1. **`Recipe.swift`** — delete the stored `heroImageURL: URL?` (`:16`) and its references in the designated init (`:38`, `:51`) and the convenience init `init(dto:)` (`:139`). **KEEP `RecipeDTO.heroImageURL`** (`:67`, wire-format, exercised by golden `RecipeParsingTests`). **Fix `RecipeDTO.init(from model:)` at `:121`** — change `self.heroImageURL = model.heroImageURL` to `self.heroImageURL = nil` (the model field no longer exists).
2. **`CookingSession.swift`** — delete the `@Relationship(deleteRule: .cascade) var chatHistory: [ChatMessage]` (`:13`), its init param (`:23`), and its assignment (`:32`).
3. **`Ingredient.swift`** — delete `@Model final class Ingredient` and the `extension Ingredient { convenience init(dto:) }` (`:35-39`). **KEEP `struct IngredientDTO`.** **Delete `IngredientDTO.init(from model: Ingredient)` at `:28-32`** (its parameter type is gone).
4. **`ChatMessage.swift`** — **relocate `enum ChatRole`** (`:4-6`) to a new `coockery app/Models/ChatRole.swift` BEFORE deleting the `@Model`. `ChatRole` is consumed by `ChatTurn` (`AIClient.swift:24`), `RecipeChatMessage.swift:11`, `ChatBubble.swift:4`, `ChatViewModel.swift:9` — a naive file delete breaks all of these. After relocating, delete `@Model final class ChatMessage`. Wire `ChatRole.swift` into the app target via `wire_cokkery.rb` (`ensure_file(root_group['Models'], 'ChatRole.swift', app, :source)`).
5. **Preview containers** — three sites list dropped types and will be COMPILE errors (not "canvas crashes") once the types are gone. Remove `Ingredient.self` and `ChatMessage.self` from each: `HomeView.swift:466`, `RecipeChatView.swift:442`, **`RecipeSuggestionsView.swift:266`** (NOT `CompletionView.swift:193` — that preview lists only `[Recipe.self, CookingStep.self]`). `RecipeSuggestionsView` is deleted in WP9; until then it must compile, so fix it here.

#### 6.3 Migration plan

`CokkeryMigrationPlan.swift`:

```swift
import SwiftData

enum CokkeryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [CokkerySchemaV1.self, CokkerySchemaV2.self]
        // Track B appends CokkerySchemaV3.self; Track C appends CokkerySchemaV4.self
    }
    static var stages: [MigrationStage] {
        [migrateV1toV2]
        // Track B appends migrateV2toV3; Track C appends migrateV3toV4
    }
    static let migrateV1toV2 = MigrationStage.lightweight(
        fromVersion: CokkerySchemaV1.self,
        toVersion: CokkerySchemaV2.self
    )
}
```

#### 6.4 ModelContainer + 3-tier recovery (replaces `AppEnvironment.swift:58-72`)

```swift
static var modelContainer: ModelContainer = {
    let schema = Schema(versionedSchema: CokkerySchemaV2.self)
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
    do {                                                                 // Tier 1: normal migration
        return try ModelContainer(for: schema, migrationPlan: CokkeryMigrationPlan.self, configurations: [config])
    } catch {
        backupCorruptStore()                                             // Tier 2: back up + recreate
        UserDefaults.standard.set(true, forKey: "ckDataResetOccurred")
        do {
            return try ModelContainer(for: schema, migrationPlan: CokkeryMigrationPlan.self, configurations: [config])
        } catch {
            return try! ModelContainer(for: schema)                      // Tier 3: last resort, fresh store
        }
    }
}()

private static func backupCorruptStore() {
    let fm = FileManager.default
    guard let appSupport = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false) else { return }
    let storeURL = appSupport.appendingPathComponent("default.store")
    guard fm.fileExists(atPath: storeURL.path) else { return }
    let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
    let backup = docs.appendingPathComponent("cokkery-store-backup-\(stamp).sqlite")
    for suffix in ["", "-wal", "-shm"] {                                 // copy main + WAL + SHM siblings
        try? fm.copyItem(at: URL(fileURLWithPath: storeURL.path + suffix),
                         to: URL(fileURLWithPath: backup.path + suffix))
    }
    for suffix in ["", "-wal", "-shm"] {                                 // delete corrupt store so recreate succeeds
        try? fm.removeItem(at: URL(fileURLWithPath: storeURL.path + suffix))
    }
}
```

**Implementer MUST confirm the actual store filename/location** before relying on backup/delete. `default.store` under Application Support is the default for an unnamed `ModelConfiguration`; if this app's store differs, the backup silently no-ops. Verify on the dev iPhone in the rank-25 pass.

Add `UIFileSharingEnabled = true` to Info.plist (pure plist edit) so the Documents backup is retrievable via the Files app.

**Tier 3 banner** (the user-visible "Data reset" notice) reads `UserDefaults("ckDataResetOccurred")` in `RootTabView.onAppear` — that view-layer piece ships in **WP9**, but the FLAG is set here.

#### 6.5 pbxproj wiring

```ruby
schema_grp = ensure_group(root_group, 'Schema')
%w[CokkerySchemaV1 CokkerySchemaV2 CokkeryMigrationPlan].each do |n|
  ensure_file(schema_grp, "#{n}.swift", app, :source)
end
ensure_file(root_group['Models'], 'ChatRole.swift', app, :source)
ensure_file(tests_grp, 'MigrationTests.swift', test, :source)
```

#### 6.6 Tests — `MigrationTests.swift` (Swift Testing, on a REAL temp file)

Lightweight migration runs on the SQLite file, NOT in-memory — an in-memory test passes while the device migration fails. Pattern:

1. `let tmpURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".store")`.
2. Build a `ModelContainer(for: Schema(versionedSchema: CokkerySchemaV1.self), configurations: ModelConfiguration(schema:, url: tmpURL))`; insert a `CokkerySchemaV1.Recipe` (with steps), a `CokkerySchemaV1.CookingSession`, a `CokkerySchemaV1.Ingredient`, a `CokkerySchemaV1.ChatMessage`; `save()` + `processPendingChanges()`. (Inserting the V1 NESTED types is what makes the fixture genuinely match a real v1 device store — this is why the nested-copy structure is mandatory.)
3. Re-open the SAME `tmpURL` with `Schema(versionedSchema: CokkerySchemaV2.self)` + `migrationPlan: CokkeryMigrationPlan.self`.
4. Assert: the `Recipe` survives with name/steps intact; the `CookingSession` survives; `Recipe` fetch count unchanged; no crash. `Ingredient`/`ChatMessage` are simply not queried (their types are absent from V2).

The migration test is the gate — it MUST pass before this WP merges. Golden `EpicureGroundingTests` + `RecipeParsingTests` stay green (`RecipeParsingTests` touches only `RecipeDTO`, which retains `heroImageURL`).

---

### WP7 — View-model unit tests: HomeViewModel, RecipeChatViewModel, CookingViewModel (rank 4b)

- **Tier:** sonnet · **Opus review:** no
- **Files:** `coockery appTests/HomeViewModelTests.swift` (new), `RecipeChatViewModelTests.swift` (new), `CookingViewModelTests.swift` (new), `wire_cokkery.rb`
- **Depends on:** WP1, WP6

All use the WP1 seam `let env = AppEnvironment(testClient: MockAIClient())`; all `@MainActor`; Swift Testing (`import Testing`, `@Test`, `#expect`) to match the suite.

**HomeViewModelTests** (`HomeViewModel(env:)`):
- `analyzeSuccessPopulatesDetected` — `await vm.analyze(imageData: Data())`; `#expect(vm.detectedIngredients == MockRecipes.detectedIngredients)`; `isAnalyzing` false after.
- `suggestForCurrentIngredients` — `suggestedRecipes` populated from `MockRecipes.sample` (3 recipes).
- `analyzeErrorPath` — add a tiny `FailingAIClient` in the test file whose `analyzeIngredients` throws `AIClientError.invalidResponse`; `#expect(vm.error != nil)` and the call returns false. (Roadmap's offline-error + ingredient-loss guard are rank-5 features; test those in WP8 when they land.)

**RecipeChatViewModelTests** (`RecipeChatViewModel(env:modelContext:)`): build an in-memory context — `let c = try ModelContainer(for: Schema(versionedSchema: CokkerySchemaV2.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true)); let ctx = c.mainContext`.
- `openEndedShowsWelcome` — `init(env:modelContext:)` yields a single opener message.
- `dishInitFiresInitialReply` — the dish path calls `suggestRecipesForDish`, which the mock returns as `MockRecipes.sample` = **3 recipes** (NOT 2 — the `prefix(2)` lives only in the `recipeChat` stub, which this path doesn't call). Assert the assistant message carries **3** recipes (or assert non-empty).
- `sendAppendsUserTurn` — `vm.send("more")` appends a user `RecipeChatMessage`.
- Image-gen poll: `kickOffImageGen` → `RecipeImageService.shared.enqueueAll(client: env.apiClient, ...)` is mock-driven (`RecipeChatViewModel.swift:148`), so `isGeneratingImages` flips false within a bounded wait — assert it eventually does. (The 30s-timeout test is WP9, where the timeout is added.)

**CookingViewModelTests** (`CookingViewModel(recipe:env:)`):
- `advanceStepIncrementsIndex` — `vm.advanceStep()`; `#expect(vm.currentStepIndex == 1)`.
- `advancePastLastSetsComplete` — advance to end; `#expect(vm.isComplete && vm.showCompletion)`.
- `handleDonenessDone` advances; `handleDonenessNeedsMore` extends the timer. (Feedback generators are no-ops in tests; the LiveActivity coordinator is a safe singleton. `goBack()` is rank-7, not tested here.)

Wire all three via `wire_cokkery.rb` (`tests_grp`, `:source`). All pass deterministically against `MockAIClient`, no network. Golden tests green.

---

### WP8 — Core-loop UX triage A: capture & onboarding (friction 1–7, rank 5)

- **Tier:** sonnet · **Opus review:** no
- **Files:** `coockery app/Views/Onboarding/OnboardingView.swift`, `coockery app/Services/EquipmentPreferences.swift`, `coockery app/Views/Camera/IngredientCaptureView.swift`, `coockery app/Views/Home/HomeView.swift`, `coockery app/ViewModels/HomeViewModel.swift`, `coockery app/Views/Home/IngredientVerificationView.swift`
- **Depends on:** WP7

Per roadmap rank 5 (no schema). (1) **Onboarding pre-selection** — render gas stove + oven visually selected to match `EquipmentPreferences` default `[.gasStove, .oven]` (verified `EquipmentPreferences.swift` else-branch); bind tile selected-state to `prefs.enabled` rather than a local empty set. (2) **Camera-denied split-brain** — collapse the denied overlay (`IngredientCaptureView.swift ~:45`) and the separate bottom "Open Settings" fallback into one error surface with a single action. (3) **Silent capture catch** — set a `@State` error + retry affordance instead of the empty `catch`. (4) **Offline guard** — in `HomeView`, before `HomeViewModel.analyze`, check `ConnectivityMonitor.shared.isOnline` (verified `:10`); show an inline banner if offline (don't wait the full timeout). (5) **Persist `detectedIngredients`** to a UserDefaults buffer on `analyze` success; restore on `HomeViewModel` init. (6) **Inline tap-to-edit chips** in `IngredientVerificationView` (currently delete+re-add only).

**Tests.** Extend `HomeViewModelTests`: `analyzeWhenOfflineSetsError` (guard at the call site; assert the VM doesn't call the client / sets an offline error); `detectedIngredientsPersistAndRestore` (write buffer, new VM restores). Manual: onboarding shows 2 tiles selected; denied-camera shows one surface; capture error shows retry. Golden tests green.

---

### WP9 — Core-loop UX triage B: chat/preview/trust + save() helper + reset banner (friction 8–16, rank 6)

- **Tier:** sonnet · **Opus review:** no
- **Files:** `coockery app/Views/Chat/RecipeChatView.swift`, `coockery app/ViewModels/RecipeChatViewModel.swift`, `coockery app/Views/Recipes/RecipePreviewView.swift`, `coockery app/Views/Recipes/RecipeSuggestionsView.swift` (DELETE), `coockery app/Views/Cooking/CookingModeView.swift`, `coockery app/Models/CookingSession.swift`, `coockery app/Views/Home/HomeView.swift`, `coockery app/Views/History/HistoryView.swift`, `coockery app/Services/TimerService.swift`, `coockery app/Services/PersistenceSave.swift` (new), `coockery app/Views/Shared/RootTabView.swift`, `coockery app/Views/Completion/CompletionView.swift`, `wire_cokkery.rb`
- **Depends on:** WP7

1. **`isFavorite` from `@Query`** — in `RecipeChatView`, build `Set<UUID>` of saved recipe ids from `@Query allRecipes` and pass real `isFavorite` per card (replaces hardcoded `false` at `:241`); wire `onToggleFavorite` (empty closure ~`:247-249`) to toggle `recipe.isSaved`.
2. **`kickOffImageGen` 30s timeout** — the poll loop at `RecipeChatViewModel.swift:152-156` has no deadline (verified). Add a deadline so the `while` breaks after 30s, sets `isGeneratingImages = false` + an inline "Photos still loading" note.
3. **Remove `preferredColorScheme(.light)`** from `RecipeChatView` (`:132`); verify dark mode.
4. **Delete `RecipeSuggestionsView.swift`** — use the new `remove_file` helper: `remove_file(root_group['Views']['Recipes'], 'RecipeSuggestionsView.swift', app)` (removes group child + source-phase entry; its preview container disappears with it). Consolidate the duplicate `FlowLayout` into DesignSystem.
5. **`RecipePreviewView`** — move the safety footer above "Start cooking".
6. **Abandonment status (corrected — the dead-code fix).** The computed `.abandoned` predicate is useless unless the write path stops forging completion. **Change `CookingModeView.persistOrResumeSession` (`:106-111`)**: for stale OTHER-recipe sessions, set ONLY `s.endedAt = .now` and leave `s.isComplete = false`. Add a computed `var status` on `CookingSession` (`isComplete ? .done : (endedAt != nil ? .abandoned : .inProgress)`) — computed only, NO stored field, NO migration. `HistoryView:80-86` already renders amber "Paused" for `!isComplete`, so it now correctly shows abandoned sessions as amber. Update `HomeView`'s resume-card query (and `persistOrResumeSession`'s resume fetch at `:81-83`, predicate `isComplete == false`) to treat `isComplete == false && endedAt != nil` as NOT resumable — otherwise an abandoned session re-surfaces as a live resume card. Already-forged historical rows stay "Done" (acceptable under the no-backfill scope — state this in the PR).
7. **`TimerService` step label** — pass the real step label into `scheduleNotification` (verified `start(...stepLabel:)` at `:34`; threads `activityStepLabel`).
8. **`save(_:)` helper — 14 sites, not 7 (corrected).** New `PersistenceSave.swift`:
   ```swift
   @MainActor func save(_ ctx: ModelContext, file: StaticString = #file, line: UInt = #line) {
       do { try ctx.save() } catch { assertionFailure("save failed \(file):\(line) \(error)") }
   }
   ```
   Replace `try? context.save()` / `try? modelContext.save()` at all sites EXCEPT the one inside `RecipeSuggestionsView.swift` (deleted): `SavedRecipesView.swift:56,131`; `CompletionView.swift:149,187`; `HomeView.swift:223,295`; `RecipeChatView.swift:112,120`; `CookingModeView.swift:25,31,92,128`; `HistoryView.swift:133`; `RecipeImageService.swift:109`. Wire `PersistenceSave.swift` into the app target Services group. **Closing check:** `grep -rn "try? .*\.save()" "coockery app"` returns empty.
9. **Data-reset banner** — `RootTabView.onAppear` reads `UserDefaults("ckDataResetOccurred")` (set in WP6), shows a one-time dismissible banner, then clears the flag.

**Tests.** `RecipeChatViewModelTests.kickOffImageGenTimeoutFlipsFlag` (stub a never-completing image gen; assert `isGeneratingImages` false after the bounded deadline). `CookingSession` status test: `isComplete=false, endedAt=.now` → `.abandoned`. `save()` helper: a successful save does not assert; (DEBUG) a failing context asserts. Manual: favorite heart reflects real state; History shows amber for abandoned; dark-mode chat verified. Golden tests + full suite green.

---

## 4. Feature-Track Skeletons

These are NOT built in the foundation phase. They are scaffolded here so each track's first edit slots into a known shape. Each track is gated as the roadmap specifies.

### Track A — Hands-free Cook Mode (ranks 7–9, `track-a`)

Zero/low-schema; highest-traffic surface; protects the cook-completion event Track B mines. WPs:
- **A1 (rank 7):** `vm.goBack()` (decrement `currentStepIndex`, persist atomically via the WP9 `save()` helper; verify `onChange(of: vm.currentStepIndex)` at `CookingModeView.swift:23-26` handles the negative direction without a duplicate save) + "Previous step" ghost button (disabled on step 0); 3 contextual `ChatDrawer` chips from `currentStep` via `OnDeviceTextService`; `isIdleTimerDisabled = false` in the `scenePhase .background` handler as well as `onDisappear` (`:52-56`); `donenessMode` flag removing the dish field; cancel in-flight `DonenessCheckView` analyze on dismiss.
- **A2 (rank 8):** `TimerService` step-text duration parser (regex + on-device Foundation Models NER fallback, iOS-26 guarded), auto-start only when the step also contains a cooking verb.
- **A3 (rank 9):** `SFSpeechRecognizer` on-device voice control (NOT `AVSpeechRecognizer` — that is synthesis); `AVAudioSession(.playAndRecord, .defaultToSpeaker)`. **Creates the app's first `.entitlements` file** (none exists today); add `NSMicrophoneUsageDescription` + `NSSpeechRecognitionUsageDescription`. Entitlements wiring is novel gem work — reuse the WP0 patterns; the file is created once and reused by Track D rank 18.

### Track B — Taste Memory (ranks 10–12, `track-b`)

Additive schema; proves the migration plan in production via V2→V3. WPs:
- **B1 (rank 10):** Uncomment `CokkerySchemaV3` (add `CookingSession.rating: Int?`, `notes: String?`; `Recipe.scalingFactor: Double?`), add it to `CokkeryMigrationPlan.schemas`, append `migrateV2toV3 = .lightweight(from: V2, to: V3)`, and switch the container's target `Schema` to V3. Add a star-rating + notes row to `CompletionView`; serving-scaling control to `RecipePreviewView`; ratings in `HistoryView`/`SavedRecipesView`. **Checklist item: the migration stage append + `.schemas` append are mandatory and must ship in the same diff as the field additions — a forgotten stage silently skips migration and crashes existing users.** Add a V2→V3 `MigrationTests` case.
- **B2 (rank 11):** `TasteProfileService` (`@MainActor`) → ≤3-sentence taste clause injected into `suggestRecipes` only at 3+ rated cooks, through the WP5 sanitizer; cap clause length; measure token cost via `UsageMeter`.
- **B3 (rank 12):** `.searchable` History over name + notes; replace the "Recipe unavailable" dead-end with a metadata sheet (works for deleted recipes via denormalized `recipeName`/`notes`).

### Track C — Living Pantry (ranks 13–16, `track-c`) — GATED behind Track A + Track B stable on device

Largest schema surface; biggest prompt exposure. WPs:
- **C1 (rank 13):** Uncomment `CokkerySchemaV4` (add `PantryItem`); append it to `.schemas` and a `migrateV3toV4` stage; switch the target `Schema` to V4. Pantry sub-view on Home (not a new tab); manual add/remove; soft-deplete on cook completion (lowercased-contains vs `recipe.matchedIngredients`, normalized via `OnDeviceTextService.categorize`, false-negative-biased); heuristic expiry; `pantryClause()` into `suggestRecipes`. Same stage-append checklist as B1; add a V3→V4 `MigrationTests` case.
- **C2 (rank 14):** Sort `pantryClause()` by expiry; "Use these soon" prefix into the 5pm nudge; badge ≤3-day items; `UNCalendarNotificationTrigger` (9am) capped at 3, cancel on depletion. Copy: "Use soon," never "Expires today."
- **C3 (rank 15):** Camera bulk-add (reuse `IngredientCaptureView` with a pantry-mode flag); `HomeViewModel.addToPantry`; up to 3 photos deduped; multi-photo gated to 1 frame for top-5% 30-day-token users via `UsageMeter`.
- **C4 (rank 16):** Categorized verification chips (`OnDeviceTextService.categorize()` when count > 5) + low-confidence (<0.65) muted style.

### Track D — Plan & Shop (ranks 17–18, `track-d`) — GATED behind a working pantry

- **D1 (rank 17):** `MealPlan` + `MealSlot` as a V4→V5 lightweight stage appended to the now-proven plan; "Plan week" entry; 7-day grid; single user-initiated `gemini-3.1-flash-lite` "Generate week" call (temp 0.6) with pantry + taste + recent-history clauses; logged to `UsageMeter`.
- **D2 (rank 18):** `ShoppingList`/`ShoppingItem` by diffing plan recipes' `missingIngredients` vs non-depleted `PantryItem`s; "Export to Reminders" via EventKit; add `com.apple.developer.eventkit-write` to the rank-9 entitlements file (single coordinated edit) + `NSRemindersUsageDescription`.

---

## 5. Risks (build-time, ranked by severity)

1. **(P0-class) Migration silent data loss.** If `CokkerySchemaV1`'s nested copies don't replicate the live attribute options + delete rules EXACTLY, the V1 hash won't match the on-disk store, staged migration fails version detection, and the Tier-2 recovery wipes the device while `MigrationTests` (built from the same V1) passes green. Mitigation: nested-copy structure (§6.1), the on-disk temp-file `MigrationTests` (§6.6), the rank-25 on-device pass against real V1 data, and the 3-tier backup that preserves the corrupt store to Documents. **Opus review required on WP6.**

2. **(P0-class) Concurrency conformance.** `@MainActor` on the `GeminiClient` class cannot witness the synchronous `chatStream` requirement under Swift 6 / strict concurrency — the fix annotates only `init`. If a later toolchain bump to Swift 6 mode surfaces other conformance issues, they must be resolved without re-introducing class-level `@MainActor` on a type conforming to a non-isolated protocol with synchronous requirements. **Opus review required on WP3 and WP4.**

3. **`ChatRole` relocation (WP6).** `enum ChatRole` lives in `ChatMessage.swift:4` and is consumed by 4 other files. It MUST be relocated to `Models/ChatRole.swift` and wired into the app target BEFORE deleting `@Model ChatMessage`, or `AIClient.swift`, `RecipeChatMessage.swift`, `ChatBubble.swift`, and `ChatViewModel.swift` fail to compile.

4. **Cross-reference compile breaks (WP6).** `RecipeDTO.init(from model:)` at `Recipe.swift:121` and `IngredientDTO.init(from model:)` at `Ingredient.swift:28-32` reference dropped fields/types — both must be edited in the same diff (§6.2). These are compile blockers WITHIN WP6, not later.

5. **`MockAIClient` missing `@testable import` (WP1).** Without `@testable import coockery_app`, the file does not compile in the test target and the entire harness fails at first build. Plain `import` is insufficient (types are `internal`).

6. **Store-path assumption for backup (WP6).** `backupCorruptStore` assumes `default.store` under Application Support. If this app's unnamed `ModelConfiguration` uses a different path, the backup silently no-ops. Confirm on device before relying on it.

7. **`RecipeDTO.heroImageURL` must be KEPT (WP6).** It is wire-format, exercised by golden `RecipeParsingTests.decodesValidJSON`. Only the `@Model Recipe.heroImageURL` is dropped. Conflating them breaks a golden test.

8. **Run Script ordering/idempotency (WP5).** The credential guard must be appended after the resources copy (it is, via `new_shell_script_build_phase`) and guarded by name so re-running `wire_cokkery.rb` doesn't duplicate it (it is, §WP5).

9. **`RecipeSuggestionsView` deletion (WP9).** The gem must remove BOTH the group child reference AND the source-phase entry, or the build errors on a missing file. The `remove_file` helper (WP0) does both; it is new gem code and a fresh failure surface — verify the build after.

10. **Abandonment write-path change (WP9).** Changing `persistOrResumeSession` to leave `isComplete = false` makes the `.abandoned` status reachable but ALSO risks re-surfacing abandoned sessions as live resume cards — the Home resume-card query and the resume fetch predicate must be updated in the same diff (§WP9 item 6).

11. **Feature-track stage appends (Tracks B/C/D).** The most common solo-dev mistake is adding the model fields but forgetting to append the `MigrationStage` to `.stages` AND the schema to `.schemas` — which silently skips migration and crashes existing users. Each track WP carries this as an explicit checklist item, and each adds a `MigrationTests` case for its new boundary.

12. **VertexAuth test fixture (WP4).** `mintToken` signs a JWT before any network I/O and `KeychainService` is non-injectable, so the URLProtocol stub is unreachable without a seeded fixture credential in the real Keychain (app-hosted tests). Tests that skip seeding fail for the wrong reason.
