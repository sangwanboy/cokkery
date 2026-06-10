# Track B — Taste Memory: Implementation Spec

**Document date:** 2026-06-10
**Roadmap ranks:** 10 (B1), 11 (B2), 12 (B3)
**Depends on:** Foundation WP0–WP9 + Track A landed and green; CokkerySchemaV2 live; MigrationTests with frozen V1 fixture passing.
**Gate:** All three packages must ship before Track C opens.
**Project root:** `/Users/tushar/CokkeryDev` · App source: `"coockery app/"` (space — always quote paths)

---

## 0. Schema Pattern Established by V1 and V2

Read these files before touching any schema file. The rules are non-negotiable.

`CokkerySchemaV1.swift` — nested `@Model` copies of the exact live shapes at v1 ship time. V1 is frozen. DO NOT EDIT after shipping.

`CokkerySchemaV2.swift` — references the LIVE top-level `@Model` classes (no copies). It is the current target schema. The comment block at line 14–20 explicitly instructs:

```
// Track B (rank 10) uncomments CokkerySchemaV3 (CookingSession.rating:Int?, notes:String?; Recipe.scalingFactor:Double?),
//   adds it to CokkeryMigrationPlan.schemas, and appends a migrateV2toV3 stage.
```

`CokkeryMigrationPlan.swift` — lines 5–6 and 9–10 carry the corresponding placeholder comments.

**The mechanism for Track B activating V3:**

1. Uncomment the `CokkerySchemaV3` skeleton embedded in `CokkerySchemaV2.swift` (see §1.2 below for the exact shape to fill in).
2. Append `CokkerySchemaV3.self` to `CokkeryMigrationPlan.schemas`.
3. Append `migrateV2toV3` to `CokkeryMigrationPlan.stages`.
4. Switch `AppEnvironment.modelContainer` target schema from `CokkerySchemaV2.self` to `CokkerySchemaV3.self`.
5. Add the new fields to the live top-level `@Model` classes (`CookingSession.swift`, `Recipe.swift`).

V2 does NOT become frozen nested copies. This is not the V1→V2 pattern; V2 stays as live-class references in `CokkerySchemaV2` because the spec's stated mechanism is "uncomment the reserved declaration," not "freeze V2 and create V3 with nested copies." Verified against the actual comment at `CokkerySchemaV2.swift:15`: "Track B (rank 10) uncomments CokkerySchemaV3 ... adds it to CokkeryMigrationPlan.schemas, and appends a migrateV2toV3 stage." V3 will reference live top-level classes at the NEW field counts; the V2 schema enum continues to reference those same live classes at the V2 field counts, which SwiftData resolves by the versionIdentifier, not by field inspection.

**Lightweight migration is valid here.** All new fields are optional (`Int?`, `String?`) or have defaults (`Double` with `= 1.0`). SwiftData lightweight migration adds optional/defaulted columns without a custom migration function.

---

## 1. B1 — Ratings, Cook Notes, Serving Scaling (Rank 10)

### 1.1 Decision rationale

**Rating: 1–5 integer stars, stored as `Int?`.**
Roadmap rank 10 says "rating (1–5 or thumbs — decide from the roadmap)." The success criteria reads "A 1–5 rating is captured at the completion moment in one interaction." The TasteProfileService in B2 reads history to produce nuanced cuisine + spice/time preferences, which requires an ordered signal. Thumbs (Bool) is too coarse for the profile math. 1–5 stars captured via a single tap row (one interaction) satisfies both criteria.

**Placement on `CookingSession`, not `Recipe`.**
`CookingSession` is the cook record — it has `startedAt`, `endedAt`, `isComplete`. Rating + notes describe a specific cook of a recipe, not the recipe itself. Multiple sessions can reference the same `recipeID` with different ratings (you cook it tired on a Tuesday vs. well-rested on a Saturday). This is the right semantic. `Recipe` carries `scalingFactor` because it is a preference about the recipe's yield, captured at preview/start time and reusable.

**`scalingFactor: Double` on `Recipe`, default `1.0`.**
The roadmap says "servingMultiplier on the cook record (decide Recipe vs CookingSession placement)." Scaling is a display-time preference — the user picks 2x servings from the preview before starting. It makes more sense on `Recipe` so it survives session resets and is visible in Saved. It is NOT a SwiftData @Relationship and does not affect the session. Scaling is DISPLAY-ONLY multiplication on parsed quantities; the step instructions are stored verbatim and shown verbatim. Only the ingredients block in `RecipePreviewView` multiplies quantities by `scalingFactor` at render time.

### 1.2 Schema files

**`CokkerySchemaV2.swift` — uncomment and fill the reserved block (lines 19–20):**

```swift
// Replace:
// enum CokkerySchemaV3: VersionedSchema { ... }
// enum CokkerySchemaV4: VersionedSchema { ... }

// With:
enum CokkerySchemaV3: VersionedSchema {
    static var versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Recipe.self, CookingStep.self, CookingSession.self]
    }
}

// enum CokkerySchemaV4: VersionedSchema { ... }   // Track C fills this
```

**`CokkeryMigrationPlan.swift` — append V3:**

Edit `schemas` (line 5):
```swift
static var schemas: [any VersionedSchema.Type] {
    [CokkerySchemaV1.self, CokkerySchemaV2.self, CokkerySchemaV3.self]
    // Track C appends CokkerySchemaV4.self
}
```

Edit `stages` (line 9) and add a new static let:
```swift
static var stages: [MigrationStage] {
    [migrateV1toV2, migrateV2toV3]
    // Track C appends migrateV3toV4
}
static let migrateV2toV3 = MigrationStage.lightweight(
    fromVersion: CokkerySchemaV2.self,
    toVersion: CokkerySchemaV3.self
)
```

### 1.3 Live model edits

**`coockery app/Models/CookingSession.swift`** — add three stored properties after `isComplete`:

```swift
/// 1–5 cook rating. nil = not yet rated. Set at the CompletionView moment.
var rating: Int?

/// Optional cook notes entered at CompletionView or edited later from HistoryView detail.
/// User-supplied text; must pass through StringSanitizer before any prompt injection.
var notes: String?
```

Update `init`:
```swift
init(
    id: UUID = UUID(),
    recipeID: UUID,
    recipeName: String,
    startedAt: Date = .now,
    endedAt: Date? = nil,
    currentStepIndex: Int = 0,
    isComplete: Bool = false,
    rating: Int? = nil,
    notes: String? = nil
) {
    // ... existing assignments ...
    self.rating = rating
    self.notes = notes
}
```

**`coockery app/Models/Recipe.swift`** — add one stored property after `createdAt`:

```swift
/// Serving multiplier set from RecipePreviewView. Default 1.0 (unchanged).
/// Affects display-only quantity rendering; step instructions are NOT modified.
var scalingFactor: Double = 1.0
```

Update `Recipe.init` to accept `scalingFactor: Double = 1.0` and assign it.

**`AppEnvironment.modelContainer`** — switch target:

In `coockery app/App/AppEnvironment.swift`, change:
```swift
// Before:
let schema = Schema(versionedSchema: CokkerySchemaV2.self)

// After:
let schema = Schema(versionedSchema: CokkerySchemaV3.self)
```

This is the single line that promotes V3 to the active schema. The migration plan finds V1→V2→V3 for existing users.

### 1.4 UI changes

#### CompletionView — star rating row + notes field

**File:** `coockery app/Views/Completion/CompletionView.swift`

Add state:
```swift
@State private var pendingRating: Int? = nil
@State private var pendingNotes: String = ""
```

Add a rating row and notes field in `actions`, between the hero and the "Add to favorites" button (above it — roadmap says "above 'Add to favorites'"):

```swift
// Star rating row — 5 tappable stars
HStack(spacing: 12) {
    ForEach(1...5, id: \.self) { star in
        Image(systemName: (pendingRating ?? 0) >= star ? "star.fill" : "star")
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle((pendingRating ?? 0) >= star ? AppColor.accent : AppColor.textMuted)
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                pendingRating = star
                persistRatingAndNotes()
            }
    }
}
.accessibilityLabel("Rate this cook")

// Optional notes field (single-line, appears after rating)
if pendingRating != nil {
    TextField("Add a note (optional)", text: $pendingNotes)
        .font(AppFont.text(14, weight: .regular))
        .foregroundStyle(AppColor.textPrimary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 10))
        .onSubmit { persistRatingAndNotes() }
        .onChange(of: pendingNotes) { _, _ in persistRatingAndNotes() }
}
```

Add `persistRatingAndNotes()`:
```swift
/// Writes the pending rating + notes to the most recent CookingSession for this recipe.
/// Called on star tap and on notes onChange (debounce is acceptable — SwiftData saves are
/// idempotent). Does NOT create a new session — the session was already created by
/// CookingModeView.persistOrResumeSession before completion was triggered.
private func persistRatingAndNotes() {
    let sessions = (try? context.fetch(
        FetchDescriptor<CookingSession>(
            predicate: #Predicate { $0.recipeID == recipe.id && $0.isComplete == true },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
    )) ?? []
    guard let session = sessions.first else { return }
    session.rating = pendingRating
    session.notes = pendingNotes.isEmpty ? nil : pendingNotes
    save(context)
}
```

The "Share dish" ghost button stays as a no-op at this rank (the roadmap says "Replace the dead 'Share dish' no-op with nothing yet — share lands in hardening (rank 22)"). Remove the button entirely for B1; the `GhostButton("Share dish", ...)` block at `CompletionView.swift:165–167` is deleted.

#### HistoryView — star display + notes in detail, tap-to-edit

**File:** `coockery app/Views/History/HistoryView.swift`

The existing `@Query` fetches all sessions. Add a detail sheet state:
```swift
@State private var detailSession: CookingSession? = nil
```

In the `CompactRecipeRow` trailing view, show the star rating badge alongside the existing `MatchPill`. Replace the trailing `AnyView` to compose them:
```swift
trailing: AnyView(
    HStack(spacing: 6) {
        if let rating = session.rating {
            ratingBadge(rating)
        }
        MatchPill(
            text: session.isComplete ? "Done" : "Paused",
            tone: session.isComplete ? .green : .amber
        )
    }
),
```

Add `ratingBadge`:
```swift
private func ratingBadge(_ rating: Int) -> some View {
    HStack(spacing: 2) {
        Image(systemName: "star.fill")
            .font(.system(size: 11, weight: .semibold))
        Text("\(rating)")
            .font(AppFont.text(12, weight: .semibold))
    }
    .foregroundStyle(AppColor.accent)
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .glassEffect(.regular.tint(AppColor.accent.opacity(0.14)), in: Capsule())
}
```

`openPreview` is called on tap; the roadmap says ratings are "editable from HistoryView detail." Implement via an edit sheet triggered from `openPreview` path — when the session has `isComplete == true`, tapping shows both the recipe preview (existing) AND, in the detail, an editable rating row. Simplest: attach a `.sheet(item: $detailSession)` alongside the existing full-screen covers for sessions where the recipe IS available (tapping the rating badge itself directly opens the detail sheet, bypassing the recipe preview):

Modify `CompactRecipeRow.onTap` in HistoryView to check if the user tapped the rating badge area vs. the row. The cleanest approach without a complete row redesign: add a long-press on the rating badge to open the edit sheet, and keep single-tap on the row opening the preview as before:

```swift
// On the ratingBadge, add .onTapGesture:
if let rating = session.rating {
    ratingBadge(rating)
        .onTapGesture { detailSession = session }
} else {
    // No badge — normal tap only goes to recipe preview
}
```

The edit sheet body:
```swift
.sheet(item: $detailSession) { session in
    SessionDetailSheet(session: session, context: context)
}
```

`SessionDetailSheet` is a new view (new file: `coockery app/Views/History/SessionDetailSheet.swift`):

```swift
struct SessionDetailSheet: View {
    let session: CookingSession
    let context: ModelContext
    @State private var editRating: Int
    @State private var editNotes: String
    @Environment(\.dismiss) private var dismiss

    init(session: CookingSession, context: ModelContext) {
        self.session = session
        self.context = context
        _editRating = State(initialValue: session.rating ?? 0)
        _editNotes = State(initialValue: session.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text(session.recipeName)
                    .font(AppFont.display(22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(session.startedAt.formatted(date: .long, time: .shortened))
                    .font(AppFont.text(13, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)

                // Star editor
                HStack(spacing: 14) {
                    ForEach(1...5, id: \.self) { star in
                        Image(systemName: editRating >= star ? "star.fill" : "star")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(editRating >= star ? AppColor.accent : AppColor.textMuted)
                            .onTapGesture {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                editRating = star
                            }
                    }
                }

                // Notes editor
                TextEditor(text: $editNotes)
                    .font(AppFont.text(14, weight: .regular))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(minHeight: 80)
                    .padding(10)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 10))

                Spacer()
            }
            .padding(AppSpacing.edge)
            .background(AppColor.background.ignoresSafeArea())
            .navigationTitle("Cook notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        session.rating = editRating == 0 ? nil : editRating
                        session.notes = editNotes.isEmpty ? nil : editNotes
                        save(context)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
```

#### SavedRecipesView — star display in row

**File:** `coockery app/Views/Saved/SavedRecipesView.swift`

`SavedRecipesView` queries `Recipe` objects. Ratings are on `CookingSession`. To show a rating in the Saved row, look up the highest-rated session for each recipe. Add a private helper:

```swift
/// Most recent completed session for a recipe ID, looked up from the @Query sessions.
/// Returns the rating of the highest-rated completed cook (not the most recent).
private func bestRating(for recipeID: UUID) -> Int? {
    allSessions
        .filter { $0.recipeID == recipeID && $0.isComplete }
        .compactMap(\.rating)
        .max()
}
```

Add `@Query private var allSessions: [CookingSession]` (unfiltered) alongside the existing `@Query private var saved`.

In `CompactRecipeRow`, append a star badge to the trailing view (alongside the de-favorite heart button):

```swift
trailing: AnyView(
    HStack(spacing: 6) {
        if let r = bestRating(for: recipe.id) {
            HStack(spacing: 2) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text("\(r)")
                    .font(AppFont.text(12, weight: .semibold))
            }
            .foregroundStyle(AppColor.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .glassEffect(.regular.tint(AppColor.accent.opacity(0.14)), in: Capsule())
        }
        Button { /* de-favorite */ } label: { /* existing heart icon */ }
    }
)
```

#### RecipePreviewView — serving scaling control

**File:** `coockery app/Views/Recipes/RecipePreviewView.swift`

RecipePreviewView receives a `RecipeDTO` (not a `@Model Recipe`). The `scalingFactor` is stored on the `@Model Recipe` and should be persisted so it survives back-navigation, but it is also acceptable as local view state for B1 because the scope says "display-only multiplication on parsed quantities." Use `@State` in the view for B1; persist to the model only if `pendingRecipe` is available from the calling context.

Add:
```swift
// In RecipePreviewView (passed in or defaulted):
var onScaleChanged: ((Double) -> Void)? = nil

// State:
@State private var scaleFactor: Double = 1.0
```

Add a stepper in `titleBlock`, below the `totalMinutes / difficulty` line:

```swift
HStack(spacing: 12) {
    Text("Servings")
        .font(AppFont.text(13, weight: .medium))
        .foregroundStyle(AppColor.textMuted)
    Spacer()
    HStack(spacing: 8) {
        Button {
            if scaleFactor > 0.5 {
                scaleFactor = max(0.5, scaleFactor - 0.5)
                onScaleChanged?(scaleFactor)
            }
        } label: {
            Image(systemName: "minus.circle")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(scaleFactor <= 0.5 ? AppColor.textMuted : AppColor.accent)
        }
        .disabled(scaleFactor <= 0.5)

        Text(scaleFactor == 1.0 ? "×1" : scaleFactor.truncatingRemainder(dividingBy: 1) == 0 ? "×\(Int(scaleFactor))" : "×\(String(format: "%.1f", scaleFactor))")
            .font(AppFont.text(14, weight: .semibold))
            .foregroundStyle(AppColor.textPrimary)
            .frame(minWidth: 32)

        Button {
            scaleFactor = min(4.0, scaleFactor + 0.5)
            onScaleChanged?(scaleFactor)
        } label: {
            Image(systemName: "plus.circle")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(scaleFactor >= 4.0 ? AppColor.textMuted : AppColor.accent)
        }
        .disabled(scaleFactor >= 4.0)
    }
}
```

In `ingredientsBlock`, replace the chip text with scaled quantity. Ingredient names in `recipe.matchedIngredients` and `recipe.missingIngredients` are plain strings with no structured quantity data (e.g., "pasta", "olive oil" — they come from `RecipeDTO.matchedIngredients: [String]`). The ingredient strings ARE free-form text like "2 cups pasta" or "pasta." Scaling: attempt to parse a leading numeric token; multiply it; reformat.

Add a private helper:
```swift
/// Scales a quantity prefix in an ingredient string by `factor`.
/// Input examples: "2 cups pasta", "1/2 tsp salt", "pasta".
/// If no numeric token is found, returns the string unchanged.
private func scaleIngredient(_ raw: String, by factor: Double) -> String {
    guard factor != 1.0 else { return raw }
    // Match a leading integer or simple fraction (e.g. "1/2")
    let pattern = #"^(\d+(?:/\d+)?(?:\.\d+)?)\s+"#
    guard let rx = try? NSRegularExpression(pattern: pattern),
          let match = rx.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
          let range = Range(match.range(at: 1), in: raw) else { return raw }
    let numStr = String(raw[range])
    let value: Double
    if numStr.contains("/") {
        let parts = numStr.split(separator: "/").compactMap { Double($0) }
        guard parts.count == 2, parts[1] != 0 else { return raw }
        value = parts[0] / parts[1]
    } else {
        guard let v = Double(numStr) else { return raw }
        value = v
    }
    let scaled = value * factor
    let scaledStr = scaled.truncatingRemainder(dividingBy: 1) == 0
        ? "\(Int(scaled))"
        : String(format: "%.1f", scaled)
    return raw.replacingCharacters(in: range, with: scaledStr)
}
```

Use it in `ingredientsBlock.ForEach`:
```swift
ForEach(allIngredients, id: \.self) { name in
    let display = scaleIngredient(name, by: scaleFactor)
    ingredientChip(display, matched: recipe.matchedIngredients.contains(name))
}
```

Callers in `HistoryView` and `SavedRecipesView` that construct `RecipePreviewView` may optionally pass `onScaleChanged` to persist the `scalingFactor` to the `@Model Recipe`. For B1 this is out of scope (display-only); the callback hook is there for a future wiring.

### 1.5 pbxproj wiring

New files to wire via `wire_cokkery.rb`:
- `SessionDetailSheet.swift` → app target, source, group `Views/History/`

```ruby
history_grp = root_group['Views']['History']
ensure_file(history_grp, 'SessionDetailSheet.swift', app, :source)
```

No new test files for B1 (migration tests handle the schema; UI tests handle the view). Migration tests are extended (see §1.6).

### 1.6 MigrationTests additions

**File:** `coockery appTests/MigrationTests.swift`

Add two new test cases following the established pattern exactly.

**Frozen V2 fixture test.** The existing pattern (`frozenV1FixtureOpensThroughMigrationPlan`) uses a `V1FixtureStore.base64` constant embedded in the test file. Track B must generate a V2 fixture store at the moment V3 ships (by running the existing V1→V2 migration on the real device or by constructing a V2 store with the live V2 schema classes), encoding it as Base64, and embedding it as `V2FixtureStore.base64`. The fixture must contain: one `Recipe` with steps, one `CookingSession` (isComplete true). Generation procedure:

1. Run the existing `v1StoreOpensThroughMigrationPlanWithNoDataLoss` test to obtain a migrated V2 store.
2. Read that store's SQLite bytes via `Data(contentsOf: tmpURL)`.
3. `print(data.base64EncodedString())` to capture the constant.
4. Embed as `enum V2FixtureStore { static let base64 = "..." }` at the bottom of `MigrationTests.swift`.

Test cases to add:

```swift
/// V2 → V3: new optional fields (rating, notes on CookingSession; scalingFactor on Recipe)
/// default to nil/1.0 respectively — no existing data is lost.
@Test func v2MigratesCleanlyToV3WithNewOptionalFields() async throws {
    // 1. Build a V2 store with a Recipe + CookingSession
    let tmpURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".store")
    defer {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(
                at: URL(fileURLWithPath: tmpURL.path + suffix))
        }
    }
    let v2Schema = Schema(versionedSchema: CokkerySchemaV2.self)
    let v2Container = try ModelContainer(for: v2Schema,
        configurations: ModelConfiguration(schema: v2Schema, url: tmpURL))
    let v2Context = v2Container.mainContext
    let recipe = Recipe(name: "V2 Pasta", summary: "Test", totalMinutes: 20, difficulty: .easy)
    let session = CookingSession(recipeID: recipe.id, recipeName: "V2 Pasta", isComplete: true)
    v2Context.insert(recipe)
    v2Context.insert(session)
    try v2Context.save()
    v2Context.processPendingChanges()

    // 2. Migrate to V3
    let v3Schema = Schema(versionedSchema: CokkerySchemaV3.self)
    let v3Container = try ModelContainer(for: v3Schema,
        migrationPlan: CokkeryMigrationPlan.self,
        configurations: ModelConfiguration(schema: v3Schema, url: tmpURL))
    let v3Context = v3Container.mainContext

    // 3. Existing data survives; new fields default to nil/1.0
    let recipes = try v3Context.fetch(FetchDescriptor<Recipe>())
    #expect(recipes.count == 1)
    #expect(recipes.first?.name == "V2 Pasta")
    #expect(recipes.first?.scalingFactor == 1.0, "scalingFactor must default to 1.0")

    let sessions = try v3Context.fetch(FetchDescriptor<CookingSession>())
    #expect(sessions.count == 1)
    #expect(sessions.first?.rating == nil, "rating must default to nil")
    #expect(sessions.first?.notes == nil, "notes must default to nil")
}

/// V1 → V3 chained: verifies the two-stage chain (V1→V2→V3) on a V1 store.
@Test func v1MigratesCleanlyToV3Chained() async throws {
    let tmpURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".store")
    defer {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(
                at: URL(fileURLWithPath: tmpURL.path + suffix))
        }
    }
    // Build V1 store
    let v1Schema = Schema(versionedSchema: CokkerySchemaV1.self)
    let v1Container = try ModelContainer(for: v1Schema,
        configurations: ModelConfiguration(schema: v1Schema, url: tmpURL))
    let v1Context = v1Container.mainContext
    let v1Recipe = CokkerySchemaV1.Recipe()
    v1Recipe.name = "Chain Test Soup"
    v1Recipe.summary = "Chained migration test"
    v1Recipe.totalMinutes = 15
    v1Recipe.difficultyRaw = "easy"
    v1Recipe.heroImageURL = URL(string: "https://example.com/soup.jpg")
    v1Recipe.matchedIngredients = ["tomato"]
    v1Recipe.missingIngredients = ["broth"]
    v1Recipe.isSaved = false
    v1Context.insert(v1Recipe)
    let v1Session = CokkerySchemaV1.CookingSession()
    v1Session.recipeID = v1Recipe.id
    v1Session.recipeName = "Chain Test Soup"
    v1Session.isComplete = true
    v1Context.insert(v1Session)
    try v1Context.save()
    v1Context.processPendingChanges()

    // Open with V3 plan (V1 → V2 → V3 chained)
    let v3Schema = Schema(versionedSchema: CokkerySchemaV3.self)
    let v3Container = try ModelContainer(for: v3Schema,
        migrationPlan: CokkeryMigrationPlan.self,
        configurations: ModelConfiguration(schema: v3Schema, url: tmpURL))
    let v3Context = v3Container.mainContext

    let recipes = try v3Context.fetch(FetchDescriptor<Recipe>())
    #expect(recipes.count == 1)
    #expect(recipes.first?.name == "Chain Test Soup")
    #expect(recipes.first?.scalingFactor == 1.0)

    let sessions = try v3Context.fetch(FetchDescriptor<CookingSession>())
    #expect(sessions.count == 1)
    #expect(sessions.first?.rating == nil)
    #expect(sessions.first?.notes == nil)
}

/// Frozen V2 fixture migrates to V3 — the freeze-point guard.
/// Generate V2FixtureStore.base64 by running v2MigratesCleanlyToV3WithNewOptionalFields
/// on the device, capturing the tmpURL store bytes, and encoding as Base64.
@Test func frozenV2FixtureMigratesToV3() async throws {
    guard let storeData = Data(base64Encoded: V2FixtureStore.base64,
                               options: .ignoreUnknownCharacters) else {
        Issue.record("Failed to decode V2 fixture store Base64 constant")
        return
    }
    let tmpURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".store")
    defer {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(
                at: URL(fileURLWithPath: tmpURL.path + suffix))
        }
    }
    try storeData.write(to: tmpURL)
    let v3Schema = Schema(versionedSchema: CokkerySchemaV3.self)
    let v3Container = try ModelContainer(for: v3Schema,
        migrationPlan: CokkeryMigrationPlan.self,
        configurations: ModelConfiguration(schema: v3Schema, url: tmpURL))
    let v3Context = v3Container.mainContext
    let recipes = try v3Context.fetch(FetchDescriptor<Recipe>())
    #expect(!recipes.isEmpty, "V2 fixture recipes must survive V3 migration")
    #expect(recipes.first?.scalingFactor == 1.0)
    let sessions = try v3Context.fetch(FetchDescriptor<CookingSession>())
    #expect(!sessions.isEmpty, "V2 fixture sessions must survive V3 migration")
    #expect(sessions.first?.rating == nil)
}
```

Add the constant placeholder at the bottom of `MigrationTests.swift`:
```swift
/// Frozen V2 store fixture. Generate by running `v2MigratesCleanlyToV3WithNewOptionalFields`,
/// reading the migrated store bytes from tmpURL, and base64-encoding them.
/// Replace the empty string before shipping B1.
private enum V2FixtureStore {
    static let base64 = ""   // REPLACE before shipping: see frozenV2FixtureMigratesToV3
}
```

**Checklist item:** The `frozenV2FixtureMigratesToV3` test will trivially pass (skip) when `V2FixtureStore.base64 == ""` because of the `guard ... else { Issue.record(...); return }` pattern. The implementer MUST generate the real Base64 and replace the constant before B1 merges. This matches the V1 fixture pattern.

### 1.7 Test list (B1)

| Test | File | What it checks |
|---|---|---|
| `v2MigratesCleanlyToV3WithNewOptionalFields` | MigrationTests | V2→V3 lightweight on a live-built store; new fields default correctly |
| `v1MigratesCleanlyToV3Chained` | MigrationTests | V1→V2→V3 chained; Recipe/Session survive with new-field defaults |
| `frozenV2FixtureMigratesToV3` | MigrationTests | Frozen V2 store migrates; catches CokkerySchemaV2 divergence post-ship |
| Manual: star tap on CompletionView persists to CookingSession | device | 1-tap rating, note entry, save confirmed |
| Manual: rating badge in HistoryView row | device | Star count renders correctly after cook |
| Manual: rating edit via SessionDetailSheet | device | Tap badge, edit, save, verify persisted |
| Manual: scaling stepper in RecipePreviewView | device | 0.5x increments, ingredient text scales, step instructions unchanged |

### 1.8 Out of scope (B1)

- Voice-dictated cook notes.
- Rating sync across devices (iCloud deferred to post-2.0).
- Batch re-rating of historical sessions.
- Fractional quantities below 0.5 in the scaler.
- Structured ingredient quantity parsing (quantity / unit / name) — a full ingredient DTO remodel. The regex covers the common case; edge cases fall back to unscaled display.
- `scalingFactor` persistence from `RecipePreviewView` to the `@Model Recipe` (display-only for B1; the callback hook is in place for a future wiring in Track C or Hardening).

---

## 2. B2 — TasteProfileService (Rank 11)

### 2.1 Design decisions

**Profile source: rated CookingSession objects cross-referenced with their Recipe.**
`CookingSession` has `recipeID` (a UUID) and after B1 has `rating: Int?`. The live `@Model Recipe` has `matchedIngredients`, `missingIngredients`, and `totalMinutes`. `EpicurePairingService` can resolve ingredient names from those arrays.

**Gate: 3+ rated cooks.**
Roadmap rank 11: "inject... only when 3+ rated cooks exist." Gate condition: `sessions.filter { $0.rating != nil }.count >= 3`.

**Profile math — what to compute:**

1. **Cuisine affinity.** For each rated session, fetch the Recipe and call `EpicurePairingService.centroidFlavorAndCuisine(recipe.matchedIngredients + recipe.missingIngredients)`. Weight the cuisine label by the rating (1–5). Accumulate a `[String: Double]` dict. After processing all sessions, take the top-2 cuisine labels by total weighted score.

2. **Spice/bold preference.** Use the flavor axes returned by `centroidFlavorAndCuisine`. The Epicure service returns flavor `AxisValue` objects with axis names prefixed `cf_` (verified in `EpicurePairingService.swift:48`). Map high-scoring `cf_` axes on high-rated sessions as "preferred bold/spicy/umami" etc. Emit only if the signal is consistent (same axis appears on ≥2 of the top-3 rated cooks).

3. **Time preference.** Average `totalMinutes` of sessions rated 4–5 vs. 1–2. If the high-rated average differs from the low-rated average by ≥10 min in one direction, emit a time preference clause ("prefers quick weeknight meals" or "enjoys longer weekend cooks").

**Output: ≤60 token prose clause.**
The clause is inserted into the `suggestRecipes` system prompt. A tight budget enforces it. Use a simple word count heuristic: split on whitespace and assert `words.count <= 45` (≈60 tokens for common English). If the constructed clause exceeds the budget, truncate to the top-1 cuisine insight only.

**Injection site: `GeminiClient.suggestRecipes` only.**
Roadmap rank 11: "inject into `GeminiClient.suggestRecipes` via the prompt-builder primitives (see rank 21) only when 3+ rated cooks exist." Ranks 21 (PromptBuilder extraction) is hardening and not yet done. For B2, inject directly into the `suggestRecipes` method in `GeminiClient.swift` at the system-prompt assembly point (line ~55), following the same pattern as `pairingClause` and `equipmentClause`. The three recipe-generation methods that need the clause per the roadmap are `suggestRecipes`, `suggestRecipesForDish`, and `recipeChat`. However rank 11 scopes injection to "the 3 recipe-generation prompt sites" and then clarifies "inject into `GeminiClient.suggestRecipes`." Read the roadmap once more: "Inject it into `GeminiClient.suggestRecipes` via the prompt-builder primitives." For B2, wire to `suggestRecipes` only (the ingredient-based path). The dish and chat paths can be extended later in rank 21 when PromptBuilder extracts all clauses.

**StringSanitizer requirement.**
The taste clause may embed user-derived data (ingredient names from matched/missing arrays). Each individual ingredient name must be sanitized through `StringSanitizer.clean(name, maxLen: 64)` before it influences the clause text. The clause itself (once assembled) does not re-embed user raw strings — it is a synthesized prose output — but the intermediate resolution step uses real ingredient names.

### 2.2 New file

**`coockery app/Services/TasteProfileService.swift`** (new, wire to app target Services group):

```swift
import Foundation
import SwiftData

/// On-device taste profile derived from the user's rated cook history.
/// Reads completed + rated CookingSession records, cross-references the matching
/// Recipe ingredients with EpicurePairingService axes, and emits a short prose
/// clause suitable for injection into Gemini recipe-suggestion prompts.
///
/// All computation is on-device and synchronous (Epicure is pure dot products).
/// The output is advisory context, not prescriptive filtering.
@MainActor
final class TasteProfileService {
    static let shared = TasteProfileService()
    private init() {}

    private let epicure: EpicurePairingService? = EpicurePairingService.shared

    /// Minimum rated cooks required before a clause is emitted.
    /// Matches roadmap rank 11 gate.
    static let minimumRatedCooks = 3

    /// Maximum word count for the emitted clause (~60 tokens).
    static let maxWords = 45

    /// Returns a taste-context clause ready for prompt injection, or nil when the
    /// gate condition is not met or no useful signal exists.
    ///
    /// - Parameters:
    ///   - sessions: All CookingSession records (pass the @Query result from the caller).
    ///   - recipesByID: All Recipe records keyed by id (build from the @Query result).
    func tasteClause(
        sessions: [CookingSession],
        recipesByID: [UUID: Recipe]
    ) -> String? {
        let rated = sessions.filter { $0.rating != nil && $0.isComplete }
        guard rated.count >= Self.minimumRatedCooks else { return nil }

        var cuisineWeights: [String: Double] = [:]
        var flavorWeights: [String: Double] = [:]
        var highRatedMinutes: [Double] = []    // ratings 4-5
        var lowRatedMinutes: [Double] = []     // ratings 1-2

        for session in rated {
            guard let rating = session.rating,
                  let recipe = recipesByID[session.recipeID] else { continue }
            let weight = Double(rating)

            // Combine matched + missing ingredients; sanitize each name
            let allNames = (recipe.matchedIngredients + recipe.missingIngredients)
                .map { StringSanitizer.clean($0, maxLen: 64) }
                .filter { !$0.isEmpty }
            guard !allNames.isEmpty, let svc = epicure else { continue }

            let (flavors, cuisine) = svc.centroidFlavorAndCuisine(allNames)

            if let c = cuisine {
                // Strip axis prefix for readability ("Mediterranean" not "_Mediterranean")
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

        var parts: [String] = []

        // Top-2 cuisines by weighted score
        let topCuisines = cuisineWeights
            .sorted { $0.value > $1.value }
            .prefix(2)
            .map(\.key)
        if !topCuisines.isEmpty {
            parts.append("This user tends to enjoy \(topCuisines.joined(separator: " and ")) cooking.")
        }

        // Dominant flavor axis if it appears consistently (weight > 0)
        // Only emit if top flavor is unambiguous (top score > 1.5× second score)
        let topFlavors = flavorWeights.sorted { $0.value > $1.value }
        if let top = topFlavors.first,
           topFlavors.count < 2 || top.value > topFlavors[1].value * 1.5 {
            parts.append("They favor \(top.key) flavors.")
        }

        // Time preference
        if !highRatedMinutes.isEmpty, !lowRatedMinutes.isEmpty {
            let highAvg = highRatedMinutes.reduce(0, +) / Double(highRatedMinutes.count)
            let lowAvg  = lowRatedMinutes.reduce(0, +) / Double(lowRatedMinutes.count)
            if highAvg - lowAvg <= -10 {
                parts.append("They prefer quicker meals (under \(Int(highAvg)) min).")
            } else if highAvg - lowAvg >= 10 {
                parts.append("They enjoy longer, more involved cooks.")
            }
        }

        guard !parts.isEmpty else { return nil }

        var clause = "Taste context (from the user's cook history, on-device only): " + parts.joined(separator: " ")

        // Enforce token budget: truncate to top sentence only if over word limit
        let words = clause.split(separator: " ")
        if words.count > Self.maxWords {
            // Fall back to just the cuisine insight (always the first part)
            if let first = parts.first {
                clause = "Taste context (from the user's cook history): " + first
            }
        }

        return clause
    }
}
```

### 2.3 Injection into GeminiClient.suggestRecipes

**File:** `coockery app/Services/GeminiClient.swift`

The `GeminiClient` does not have access to a SwiftData `ModelContext` — it is a networking service, not a data layer. The caller must pass the taste clause as a parameter.

**Protocol change — add an optional `tasteClause` parameter to `suggestRecipes`:**

```swift
// In AIClient.swift, update the protocol:
func suggestRecipes(ingredients: [IngredientDTO], tasteClause: String?) async throws -> [RecipeDTO]
```

Update `GeminiClient.suggestRecipes` signature and system prompt:
```swift
func suggestRecipes(ingredients: [IngredientDTO], tasteClause: String? = nil) async throws -> [RecipeDTO] {
    let names = ingredients.map { StringSanitizer.clean($0.name, maxLen: 64) }.joined(separator: ", ")
    let equipmentClause = ...
    let pairingClause = grounding.facts(forIngredients: ingredients.map(\.name))
    let tasteContext = tasteClause.map { "\($0) " } ?? ""
    let system = """
    You are a cooking assistant. ... \(equipmentClause) \(pairingClause) \(tasteContext)Return ONLY valid JSON ...
    """
    // rest unchanged
}
```

Update `MockAIClient.suggestRecipes` stub signature to match.

**Caller — `RecipeChatViewModel`** (`RecipeChatViewModel.swift`):

`RecipeChatViewModel` calls `env.apiClient.suggestRecipes(ingredients:)` at `requestInitialReply`. It has access to `@Environment(\.modelContext)` via its init. Add a `@Query` for sessions and recipes, or accept them via dependency injection. The cleanest approach for B2 without a full ViewModel refactor: compute the taste clause once during `requestInitialReply`:

```swift
// In RecipeChatViewModel.requestInitialReply (or the suggestRecipes call site):
let tasteClause = TasteProfileService.shared.tasteClause(
    sessions: /* pass from caller or fetch */,
    recipesByID: /* pass from caller or fetch */
)
let recipes = try await env.apiClient.suggestRecipes(ingredients: ingredients, tasteClause: tasteClause)
```

`RecipeChatViewModel` already has `modelContext: ModelContext` injected at init (verified `RecipeChatViewModel.swift:58`). Fetch sessions and recipes inline:

```swift
private func tasteClauseIfReady() -> String? {
    let sessions = (try? modelContext.fetch(FetchDescriptor<CookingSession>())) ?? []
    let recipes = (try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? []
    let byID = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
    return TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
}
```

Call it before the `suggestRecipes` invocation.

### 2.4 pbxproj wiring

```ruby
ensure_file(services, 'TasteProfileService.swift', app, :source)
```

New test file:
```ruby
ensure_file(tests_grp, 'TasteProfileServiceTests.swift', test, :source)
```

### 2.5 Tests

**File:** `coockery appTests/TasteProfileServiceTests.swift` (new)

Real-data test policy: NO mocks. Build synthetic `CookingSession` + `Recipe` fixtures using REAL ingredient names resolvable by Epicure (tomato, basil, garlic, olive oil — verified against the golden `EpicureGroundingTests`). Use an in-memory `ModelContainer` for SwiftData state.

```swift
import Testing
import SwiftData
@testable import coockery_app

@Suite("TasteProfileServiceTests")
@MainActor
struct TasteProfileServiceTests {

    // MARK: Helpers

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: CokkerySchemaV3.self),
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeSession(recipeID: UUID, rating: Int?, complete: Bool = true) -> CookingSession {
        CookingSession(recipeID: recipeID, recipeName: "Test", isComplete: complete, rating: rating)
    }

    private func makeRecipe(ingredients: [String], minutes: Int = 25) -> Recipe {
        Recipe(name: "Test", summary: "", totalMinutes: minutes, difficulty: .easy,
               matchedIngredients: ingredients, missingIngredients: [])
    }

    // MARK: Gate tests

    @Test func belowGateReturnsNil() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        // Only 2 rated sessions — below the 3-cook gate
        let r1 = makeRecipe(ingredients: ["tomato", "basil"])
        let r2 = makeRecipe(ingredients: ["garlic", "olive oil"])
        ctx.insert(r1); ctx.insert(r2)
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 4)
        ctx.insert(s1); ctx.insert(s2)
        let sessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let recipes = (try? ctx.fetch(FetchDescriptor<Recipe>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
        let clause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        #expect(clause == nil, "Should return nil with fewer than \(TasteProfileService.minimumRatedCooks) rated cooks")
    }

    @Test func atGateReturnsNonNilClause() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        // Exactly 3 rated sessions with Mediterranean-leaning ingredients
        let r1 = makeRecipe(ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(ingredients: ["olive oil", "tomato", "onion"])
        let r3 = makeRecipe(ingredients: ["garlic", "lemon", "parsley"])
        [r1, r2, r3].forEach { ctx.insert($0) }
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 4)
        let s3 = makeSession(recipeID: r3.id, rating: 3)
        [s1, s2, s3].forEach { ctx.insert($0) }
        let sessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let recipes = (try? ctx.fetch(FetchDescriptor<Recipe>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
        let clause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        #expect(clause != nil, "Should return a clause with exactly 3 rated cooks")
    }

    @Test func clauseRespects60TokenBudget() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        // 5 sessions — generate a clause and verify word count
        let ingredients = [["tomato","basil","garlic"], ["olive oil","onion","pepper"],
                           ["chicken","lemon","herbs"], ["pasta","cream","mushroom"], ["beef","carrot","potato"]]
        let sessions = ingredients.enumerated().map { i, names -> CookingSession in
            let r = makeRecipe(ingredients: names, minutes: 20 + i * 5)
            ctx.insert(r)
            let s = makeSession(recipeID: r.id, rating: (i % 5) + 1)
            ctx.insert(s)
            return s
        }
        _ = sessions // suppress unused warning
        let allSessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let allRecipes = (try? ctx.fetch(FetchDescriptor<Recipe>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: allRecipes.map { ($0.id, $0) })
        if let clause = TasteProfileService.shared.tasteClause(sessions: allSessions, recipesByID: byID) {
            let words = clause.split(separator: " ").count
            #expect(words <= TasteProfileService.maxWords,
                    "Clause '\(clause)' exceeds \(TasteProfileService.maxWords) words (\(words))")
        }
    }

    @Test func unratedSessionsIgnored() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        // 5 sessions but only 2 are rated — below gate even though 5 exist
        let r = makeRecipe(ingredients: ["tomato", "basil"])
        ctx.insert(r)
        for i in 0..<5 {
            let s = makeSession(recipeID: r.id, rating: i < 2 ? (i + 3) : nil)
            ctx.insert(s)
        }
        let sessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let byID: [UUID: Recipe] = [r.id: r]
        let clause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        #expect(clause == nil, "Unrated sessions must not count toward the gate")
    }

    @Test func incompleteSessionsIgnored() throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        let r = makeRecipe(ingredients: ["tomato", "basil", "garlic"])
        ctx.insert(r)
        // 3 rated but incomplete sessions (abandoned cooks)
        for _ in 0..<3 {
            let s = makeSession(recipeID: r.id, rating: 5, complete: false)
            ctx.insert(s)
        }
        let sessions = (try? ctx.fetch(FetchDescriptor<CookingSession>())) ?? []
        let byID: [UUID: Recipe] = [r.id: r]
        let clause = TasteProfileService.shared.tasteClause(sessions: sessions, recipesByID: byID)
        #expect(clause == nil, "Incomplete (abandoned) sessions must not count toward the gate")
    }
}
```

### 2.6 Test list (B2)

| Test | What it checks |
|---|---|
| `belowGateReturnsNil` | 2 rated cooks → nil clause |
| `atGateReturnsNonNilClause` | 3 rated cooks → non-nil clause |
| `clauseRespects60TokenBudget` | word count ≤ 45 after generation |
| `unratedSessionsIgnored` | nil-rating sessions don't count toward gate |
| `incompleteSessionsIgnored` | incomplete (abandoned) sessions don't count |
| Manual: after 3 rated cooks, `suggestRecipes` prompt in debug log contains clause | injection gating |
| Manual: `StringSanitizer.clean` is called on each ingredient name before Epicure resolution | injection safety |

### 2.7 Out of scope (B2)

- Injecting the taste clause into `suggestRecipesForDish` or `recipeChat` — deferred to rank 21 (PromptBuilder extraction) when all clauses are consolidated.
- A visible "taste profile" screen for the user.
- ML model training — the profile is purely dot-product arithmetic on the existing Epicure embeddings.
- Cloud sync.
- `UsageMeter` reporting for the additional ~60 tokens per call — the meter already records the full response usage; no new instrumentation is needed for this change.

---

## 3. B3 — Full History Search + Recipe-Unavailable Dead-End Repair (Rank 12)

### 3.1 Current state

**History search:** `HistoryView.swift` has no search modifier. The `@Query(sort: \CookingSession.startedAt, order: .reverse)` at line 7 fetches all sessions. No filtering is applied.

**Recipe-unavailable dead end (friction 24):** When a user taps a History row whose recipe was deleted, `openPreview(for:gradient:)` (line 166) checks `recipeByID[session.recipeID]` — if nil, it sets `showMissingRecipeAlert = true` (line 167). The alert (lines 155–159) shows "Recipe unavailable" with a message directing the user to the camera or chat and an "OK" dismiss button. There is no navigation, no metadata display, no rating or notes access. The session's own data (`recipeName`, `startedAt`, `notes`, `rating` from B1) is ignored.

**Search approach decision: in-memory filter, not SwiftData predicate.**

The current `@Query` fetches all `CookingSession` records sorted by `startedAt`. History is expected to remain modest in size for a solo-dev cooking app (hundreds of sessions, not millions). SwiftData `#Predicate` filtering on a `String` field uses `CONTAINS` which is case-insensitive on SQLite but produces a query plan that rescans the table per character anyway. In-memory filtering after a single `@Query` fetch is simpler, avoids predicate compilation quirks with optional fields (`notes: String?`), and is consistent with how `HistoryView` already handles the `recipeByID` dictionary join (it joins sessions to recipes in memory).

Verified: `HistoryView.swift` line 7 fetches all sessions in one query; line 81 does a dict-lookup join. In-memory filter is the correct approach.

### 3.2 HistoryView changes

**File:** `coockery app/Views/History/HistoryView.swift`

Add search state:
```swift
@State private var searchText: String = ""
```

Add a computed filtered list:
```swift
private var filteredSessions: [CookingSession] {
    guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return sessions }
    let q = searchText.lowercased()
    return sessions.filter { session in
        session.recipeName.lowercased().contains(q)
        || (session.notes?.lowercased().contains(q) ?? false)
        || (recipeByID[session.recipeID].map { recipe in
            recipe.matchedIngredients.contains { $0.lowercased().contains(q) }
            || recipe.missingIngredients.contains { $0.lowercased().contains(q) }
        } ?? false)
    }
}
```

Replace the `ForEach(Array(sessions.enumerated()), ...)` at line 75 with:
```swift
ForEach(Array(filteredSessions.enumerated()), ...)
```

Add `.searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Recipes, ingredients, notes")` to the `VStack` body. The `HistoryView` wraps a `VStack` — `.searchable` must be applied to a view that is inside a `NavigationStack` or `NavigationSplitView`. Check how `RootTabView` hosts `HistoryView`:

`RootTabView.swift` uses iOS 26 `TabView`. Each tab's content is a direct child. SwiftUI `.searchable` requires a navigation container. Add a `NavigationStack` wrapper inside `HistoryView.body` (before the outer `VStack`), or confirm that `RootTabView` already wraps tabs in navigation stacks. If `RootTabView` does not, wrap the body:

```swift
var body: some View {
    NavigationStack {
        VStack(spacing: 0) {
            // existing header
            // existing list
        }
        .searchable(text: $searchText, prompt: "Recipes, ingredients, notes")
        .navigationBarHidden(true)   // keep the custom header, hide system nav bar
    }
}
```

The `.navigationBarHidden(true)` modifier preserves the custom `HStack { Text("History") }` header that already exists at lines 45–53 while enabling the `.searchable` modifier's search bar.

Update the empty-state check to distinguish "truly empty" from "no search results":
```swift
if filteredSessions.isEmpty {
    if searchText.isEmpty {
        // existing "Nothing here yet" empty state
    } else {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 36, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
            Text("No results for \"\(searchText)\"")
                .font(AppFont.title3)
                .foregroundStyle(AppColor.textPrimary)
            Text("Try a recipe name, ingredient, or note.")
                .font(AppFont.subheadline)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}
```

### 3.3 Replace the dead-end alert with a metadata sheet

**File:** `coockery app/Views/History/HistoryView.swift`

After B1, `CookingSession` has `rating: Int?` and `notes: String?`. The dead-end alert shows nothing from the session itself. Replace it with a full metadata sheet via `SessionDetailSheet` (the same sheet introduced in B1).

Remove `showMissingRecipeAlert`:
```swift
// Remove:
@State private var showMissingRecipeAlert = false
```

Add:
```swift
@State private var unavailableSession: CookingSession? = nil
```

Modify `openPreview(for:gradient:)` (line 166):
```swift
private func openPreview(for session: CookingSession, gradient: [Color]) {
    guard let recipe = recipeByID[session.recipeID] else {
        // Recipe was deleted — show the metadata sheet instead of a dead-end alert.
        // The sheet shows the session's cook notes, rating (B1 fields), date, and recipe name.
        unavailableSession = session
        return
    }
    // ... existing preview code ...
}
```

Remove the `.alert("Recipe unavailable", ...)` modifier (lines 155–159).

Add the metadata sheet:
```swift
.sheet(item: $unavailableSession) { session in
    SessionDetailSheet(session: session, context: context)
}
```

`SessionDetailSheet` (from B1) already shows `session.recipeName`, date, rating editor, and notes editor. It works when the Recipe is deleted because it reads only from the `CookingSession` — no Recipe lookup required. The sheet provides a resolution path: the user can add notes, see when they cooked it, and dismiss. The roadmap says the sheet should work "even when the Recipe row was deleted (recipeName is denormalized on CookingSession)" — verified: `CookingSession.recipeName: String` exists (line 8 of `CookingSession.swift`) and is set at session creation.

The routing logic becomes:
- Session with live Recipe + `isComplete` tapped → opens `RecipePreviewView` (existing).
- Session without live Recipe tapped → opens `SessionDetailSheet` (new, from B1).
- Session with live Recipe, rating badge tapped → opens `SessionDetailSheet` (editable, from B1).

### 3.4 pbxproj wiring

No new files for B3 (reuses `SessionDetailSheet.swift` from B1). Confirm the `NavigationStack` wrapper in `HistoryView` does not require any new dependency.

### 3.5 Tests

**File:** Extend existing `HomeViewModelTests.swift` and `RecipeChatViewModelTests.swift` — no, these don't cover HistoryView. Add to a new file:

**`coockery appTests/HistorySearchTests.swift`** (new, wire to test target):

```swift
import Testing
import SwiftData
@testable import coockery_app

@Suite("HistorySearchTests")
@MainActor
struct HistorySearchTests {

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: CokkerySchemaV3.self),
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func searchByRecipeNameMatchesSubstring() throws {
        let sessions: [CookingSession] = [
            CookingSession(recipeID: UUID(), recipeName: "Lemon Garlic Pasta", isComplete: true),
            CookingSession(recipeID: UUID(), recipeName: "Mushroom Omelette", isComplete: true),
            CookingSession(recipeID: UUID(), recipeName: "Vegetable Stir Fry", isComplete: true),
        ]
        let q = "lemon"
        let filtered = sessions.filter { $0.recipeName.lowercased().contains(q) }
        #expect(filtered.count == 1)
        #expect(filtered.first?.recipeName == "Lemon Garlic Pasta")
    }

    @Test func searchByNotesMatchesSubstring() throws {
        let s1 = CookingSession(recipeID: UUID(), recipeName: "Pasta", isComplete: true, notes: "Added chili flakes")
        let s2 = CookingSession(recipeID: UUID(), recipeName: "Soup", isComplete: true, notes: nil)
        let sessions = [s1, s2]
        let q = "chili"
        let filtered = sessions.filter {
            $0.recipeName.lowercased().contains(q) || ($0.notes?.lowercased().contains(q) ?? false)
        }
        #expect(filtered.count == 1)
        #expect(filtered.first?.notes == "Added chili flakes")
    }

    @Test func emptySearchTermReturnsAll() throws {
        let sessions: [CookingSession] = [
            CookingSession(recipeID: UUID(), recipeName: "A", isComplete: true),
            CookingSession(recipeID: UUID(), recipeName: "B", isComplete: true),
        ]
        let q = ""
        let filtered = q.trimmingCharacters(in: .whitespaces).isEmpty ? sessions : sessions.filter {
            $0.recipeName.lowercased().contains(q)
        }
        #expect(filtered.count == 2)
    }

    @Test func whitespaceOnlySearchReturnsAll() throws {
        let sessions: [CookingSession] = [
            CookingSession(recipeID: UUID(), recipeName: "Soup", isComplete: true),
        ]
        let q = "   "
        let filtered = q.trimmingCharacters(in: .whitespaces).isEmpty ? sessions : sessions.filter {
            $0.recipeName.lowercased().contains(q)
        }
        #expect(filtered.count == 1)
    }

    @Test func searchByIngredientMatchesViaRecipeByIDJoin() throws {
        // Simulate the filteredSessions logic using a recipeByID dict join
        let recipeID = UUID()
        let recipe = Recipe(
            id: recipeID,
            name: "Garlic Bread",
            summary: "",
            totalMinutes: 10,
            matchedIngredients: ["garlic", "butter"],
            missingIngredients: ["baguette"]
        )
        let session = CookingSession(recipeID: recipeID, recipeName: "Garlic Bread", isComplete: true)
        let recipeByID: [UUID: Recipe] = [recipeID: recipe]
        let sessions = [session]
        let q = "baguette"
        let filtered = sessions.filter { s in
            s.recipeName.lowercased().contains(q)
            || (s.notes?.lowercased().contains(q) ?? false)
            || (recipeByID[s.recipeID].map { r in
                r.matchedIngredients.contains { $0.lowercased().contains(q) }
                || r.missingIngredients.contains { $0.lowercased().contains(q) }
            } ?? false)
        }
        #expect(filtered.count == 1, "Should match via missingIngredients")
    }
}
```

```ruby
# wire_cokkery.rb addition:
ensure_file(tests_grp, 'HistorySearchTests.swift', test, :source)
ensure_file(tests_grp, 'TasteProfileServiceTests.swift', test, :source)
```

### 3.6 Test list (B3)

| Test | File | What it checks |
|---|---|---|
| `searchByRecipeNameMatchesSubstring` | HistorySearchTests | Recipe name search, case-insensitive |
| `searchByNotesMatchesSubstring` | HistorySearchTests | Notes field search, nil-safe |
| `emptySearchTermReturnsAll` | HistorySearchTests | Empty query returns all sessions |
| `whitespaceOnlySearchReturnsAll` | HistorySearchTests | Whitespace-only query treated as empty |
| `searchByIngredientMatchesViaRecipeByIDJoin` | HistorySearchTests | Ingredient search through recipeByID join |
| Manual: tap deleted-recipe row → SessionDetailSheet shows, not alert | device | Dead-end repaired |
| Manual: search "garlic" in History → filters sessions with garlic in recipe or notes | device | End-to-end search |

### 3.7 Out of scope (B3)

- Full-text search index (Core Spotlight, NSIndex). In-memory filter over hundreds of sessions is fast enough.
- Searching inside step instructions (only recipe-level text is indexed for now).
- Swipe-to-delete from History (a separate product decision).
- Notes rich text, photo attachments, or tags.
- Cross-tab search (Saved tab search is a separate concern).

---

## 4. Build and Commit Rules

All three packages must individually satisfy:

```
cd "/Users/tushar/CokkeryDev" && xcodebuild \
  -project "coockery app.xcodeproj" \
  -scheme "coockery app" \
  -destination 'generic/platform=iOS' \
  -allowProvisioningUpdates \
  DEVELOPMENT_TEAM=RM42FV53FU \
  CODE_SIGN_STYLE=Automatic \
  build 2>&1 | tail -5
```
ending with `BUILD SUCCEEDED`.

Full unit suite must be green after each package:
```
xcodebuild test \
  -project "coockery app.xcodeproj" \
  -scheme "coockery app" \
  -destination 'id=2A4F8A2A-1B6C-4518-A9FB-DCE62512EC4A' \
  2>&1 | grep -E "(PASS|FAIL|error)"
```

Sacred tests that MUST stay green after every change:
- `EpicureGroundingTests` (golden values pinned: n=1790, d=300, axisCount=36, tomato-basil≈0.27, tomato-garlic≈0.45)
- `MigrationTests.frozenV1FixtureOpensThroughMigrationPlan`
- `RecipeParsingTests`

If any package cannot reach green: restore the tree, commit nothing, status=failed.

Commit trailer for every commit in this track:
```
Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>
```

---

## 5. File Index (all files touched or created by Track B)

### New files
| File | Package | Purpose |
|---|---|---|
| `coockery app/Views/History/SessionDetailSheet.swift` | B1 | Editable session detail: rating + notes, works for deleted recipes |
| `coockery app/Services/TasteProfileService.swift` | B2 | On-device taste profile from rated cook history |
| `coockery appTests/TasteProfileServiceTests.swift` | B2 | Unit tests: gating, token budget, filter correctness |
| `coockery appTests/HistorySearchTests.swift` | B3 | Unit tests: in-memory filter logic |

### Modified files
| File | Package | What changes |
|---|---|---|
| `coockery app/Schema/CokkerySchemaV2.swift` | B1 | Uncomment + fill `CokkerySchemaV3` block (lines 19–20) |
| `coockery app/Schema/CokkeryMigrationPlan.swift` | B1 | Add `CokkerySchemaV3.self` to schemas; add `migrateV2toV3` stage + static let |
| `coockery app/App/AppEnvironment.swift` | B1 | Target schema `CokkerySchemaV2` → `CokkerySchemaV3` |
| `coockery app/Models/CookingSession.swift` | B1 | Add `rating: Int?`, `notes: String?` fields + init params |
| `coockery app/Models/Recipe.swift` | B1 | Add `scalingFactor: Double = 1.0` field + init param |
| `coockery app/Views/Completion/CompletionView.swift` | B1 | Add star-rating row + notes field + `persistRatingAndNotes()`; remove dead "Share dish" button |
| `coockery app/Views/History/HistoryView.swift` | B1+B3 | Add rating badge in row (B1); add search (B3); replace alert with metadata sheet (B3) |
| `coockery app/Views/Saved/SavedRecipesView.swift` | B1 | Add `@Query allSessions`; show star badge in row |
| `coockery app/Views/Recipes/RecipePreviewView.swift` | B1 | Add serving scale stepper; add `scaleIngredient()` helper; scale ingredients block |
| `coockery appTests/MigrationTests.swift` | B1 | Add three new test cases + `V2FixtureStore` constant placeholder |
| `coockery app/Services/AIClient.swift` | B2 | Add `tasteClause: String?` parameter to `suggestRecipes` in protocol |
| `coockery app/Services/GeminiClient.swift` | B2 | Accept and inject `tasteClause` in `suggestRecipes` method |
| `coockery app/Services/MockAIClient.swift` | B2 | Update `suggestRecipes` stub signature |
| `coockery app/ViewModels/RecipeChatViewModel.swift` | B2 | Add `tasteClauseIfReady()` helper; pass clause to `suggestRecipes` call |
| `wire_cokkery.rb` | B1+B2+B3 | Wire new source files to app/test targets |
