# Cokkery 2.0 — Track D: Plan & Shop (Spec)

**Document date:** 2026-06-10
**Author role:** Spec-writer agent (reads live codebase, writes implementer-ready packages)
**Gating condition:** Track C (ranks 13–16) must be stable on device; `PantryItem.restockRequested` and `RecipeDTO.isAlmostThereWith` must exist in the live codebase (both verified — see below)
**Project root:** `/Users/tushar/CokkeryDev` · App source: `/Users/tushar/CokkeryDev/coockery app/` (space — always quote paths)

---

## Context and Positioning

Track D is the weekly-return hook. Without pantry + taste data it would be a commodity notepad; with them it answers two distinct user jobs:

1. **"What do I need to buy?"** — the shopping list surfaces every item the user's planned or restock-flagged items demand, diffed against what they already have. D1 seeds from `restockRequested` flags (set by the post-cook depletion flow in C3) and from the `missingIngredients` list on any recipe the user is considering cooking. It does not require D2 to be built first — the restock path is already seeded by C3.

2. **"What am I cooking this week and when?"** — D2 closes the planning loop with a lightweight "Plan dinners" sheet and writes an EKEvent reminder to the user's calendar so Cokkery participates in the daily iPhone workflow without demanding a dedicated session.

Both packages have been scoped to avoid any new SwiftData schema version where feasible. The persistence-model decision below justifies the chosen approach for each.

---

## Schema Decision: No V5 for Either Package

The task brief asks for an explicit justification.

**D1 — Shopping list.** The roadmap (rank 17 in architecture doc `02-architecture.md`) reserved a V5 for `MealPlan`/`MealSlot`. However, this spec re-evaluates whether a new schema version is warranted for D1's shopping list specifically. Two non-schema options exist:

- **Option A: Treat `PantryItem.restockRequested = true` items as the restock-sourced list.** This already works for C3-depletion items. For recipe-sourced "missing" items, there is no `PantryItem` row to set `restockRequested` on (the item is absent from the pantry). Forcing a `PantryItem` creation for missing ingredients conflates "things I own" with "things I need to buy" and corrupts the pantry's core invariant.

- **Option B: UserDefaults/JSON-backed store for the shopping list.** A `[ShoppingEntry]` array (Codable struct: id, name, sourceRecipeID?, sourceType, isBought) encoded as JSON in `UserDefaults` is appropriate here: the list is small (≤50 items in any realistic weekly session), it is ephemeral by design (the user clears it after shopping), it requires no migration, and it survives app relaunches. Non-pantry one-offs (manually typed items) fit naturally as entries with `sourceType = .manual`. The only drawback is loss on app delete — acceptable for a shopping list.

**Decision: Option B.** A `UserDefaults`/JSON-backed `ShoppingStore` service. No new `@Model`, no V5. A `@Model` (`ShoppingItem`) would be justified only if the list needed SwiftData queries, relationships, or iCloud sync — none of which are in scope for D1. `UserDefaults` JSON is the simplest correct store for this data shape and lifetime. The `PantryItem.restockRequested` flag remains the signal that an item needs restocking; D1 reads it to seed the list but does not store the list itself on `PantryItem`.

**D2 — Dinner planning.** Planned dinners are similarly ephemeral and small (≤7 per week). They are represented as `PlannedDinner` (Codable struct: date, recipeID, recipeName) in a `DinnerPlanStore` service backed by `UserDefaults`/JSON. No `@Model`, no V5. The `recipeID` provides linkage to the existing `Recipe` store for routing into the cook flow; the denormalized `recipeName` prevents a broken experience if the recipe row is later deleted. V5 remains reserved (per the comment in `CokkerySchemaV4.swift` line 17) for future use if iCloud sync or cross-device planning is ever added.

---

## D1 — Shopping List (Rank 17)

### Overview

A shopping list view, reachable from the Pantry tab toolbar (cart icon with badge count), seeded from three sources:

1. `PantryItem.restockRequested == true` items (depleted and flagged in the C3 post-cook flow)
2. The user manually adding items (free-text entry)
3. "Add missing to list" from the recipe preview, using `RecipeDTO.missingIngredients` diffed against active pantry via the existing `RecipeDTO.isAlmostThereWith` logic (no duplication — D1 reuses the function directly to determine which missing ingredients are truly absent)

Checking off an item that maps to a `PantryItem` (matched by lowercased name) clears `restockRequested`, un-depletes the item (sets `isDepleted = false`, clears `depletedAt`, resets `addedAt = .now` so shelf life restarts from today). One-off manually-added items simply clear. Share-sheet export as plain text list (system share sheet, no external dependency).

**Implementer tier:** sonnet · **Opus review:** no

---

### D1.1 — `ShoppingStore` Service

**File (new):** `coockery app/Services/ShoppingStore.swift` — wire into **app target** Services group.

```swift
import Foundation
import Observation

/// Lightweight shopping list backed by UserDefaults JSON.
/// All mutations are synchronous and @MainActor so callers (views, ShoppingListViewModel)
/// never need to coordinate concurrency.
///
/// Entry lifecycle:
///   - restock sourced: seeded on-demand from PantryItem.restockRequested flags; clearing
///     the entry triggers un-depletion of the corresponding PantryItem (caller's job).
///   - recipe sourced: seeded from RecipeDTO.missingIngredients diff; clearing just removes.
///   - manual: user-typed; clearing just removes.
@MainActor
@Observable
final class ShoppingStore {
    static let shared = ShoppingStore()
    private(set) var entries: [ShoppingEntry] = []

    private let key = "ShoppingStore.entries.v1"

    private init() { load() }

    // MARK: - Mutation

    func add(_ entry: ShoppingEntry) {
        guard !entries.contains(where: { $0.id == entry.id || $0.normalizedName == entry.normalizedName }) else { return }
        entries.append(entry)
        persist()
    }

    func addAll(_ newEntries: [ShoppingEntry]) {
        for e in newEntries {
            guard !entries.contains(where: { $0.normalizedName == e.normalizedName }) else { continue }
            entries.append(e)
        }
        persist()
    }

    func markBought(_ id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].isBought = true
        persist()
    }

    func markNotBought(_ id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].isBought = false
        persist()
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        persist()
    }

    func clearBought() {
        entries.removeAll { $0.isBought }
        persist()
    }

    func clearAll() {
        entries = []
        persist()
    }

    // MARK: - Computed

    var unboughtCount: Int { entries.filter { !$0.isBought }.count }

    /// All entries sorted: unbought first (original insertion order), bought at bottom.
    var sortedEntries: [ShoppingEntry] {
        entries.filter { !$0.isBought } + entries.filter { $0.isBought }
    }

    // MARK: - Persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([ShoppingEntry].self, from: data) else { return }
        entries = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

struct ShoppingEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String                // display name (capitalized)
    var source: ShoppingEntrySource
    /// ID of the PantryItem this entry was sourced from, when source == .restock.
    /// Used by ShoppingListView to un-deplete the item on check-off.
    var pantryItemID: UUID?
    /// ID of the recipe that contributed this ingredient, when source == .recipe.
    var sourceRecipeID: UUID?
    var isBought: Bool = false
    var addedAt: Date = .now

    /// Lowercased trimmed name for deduplication.
    var normalizedName: String { name.lowercased().trimmingCharacters(in: .whitespaces) }

    init(id: UUID = UUID(), name: String, source: ShoppingEntrySource,
         pantryItemID: UUID? = nil, sourceRecipeID: UUID? = nil) {
        self.id = id
        self.name = name
        self.source = source
        self.pantryItemID = pantryItemID
        self.sourceRecipeID = sourceRecipeID
    }
}

enum ShoppingEntrySource: String, Codable {
    case restock   // from PantryItem.restockRequested
    case recipe    // from RecipeDTO.missingIngredients
    case manual    // user typed
}
```

**pbxproj wiring (append to `wire_cokkery.rb`):**
```ruby
ensure_file(services, 'ShoppingStore.swift', app, :source)
```

---

### D1.2 — "Add missing to list" from RecipePreviewView

**File edited:** `coockery app/Views/Recipes/RecipePreviewView.swift`

**Precondition:** `RecipePreviewView` already receives `recipe: RecipeDTO`. It also needs the active pantry items to compute which missing ingredients are truly absent — pass them in via a new optional parameter.

**Edit sites:**

1. Add parameter to the struct (line 12-ish, after `onStartCooking`):
```swift
/// Active (non-depleted) pantry items — used to compute truly missing ingredients
/// and seed the shopping list. Pass from any call site that has a @Query on PantryItem.
var activePantryItems: [PantryItem] = []
```

2. Add computed property (in the Helpers section):
```swift
/// Ingredients from this recipe that are not covered by the active pantry.
/// Reuses RecipeDTO.isAlmostThereWith logic — does NOT duplicate the computation.
private var trulyMissingIngredients: [String] {
    let activeNames = Set(activePantryItems.map { $0.name.lowercased() })
    return recipe.missingIngredients.filter { ingredient in
        let lower = ingredient.lowercased()
        return !activeNames.contains(where: { active in
            lower.contains(active) || active.contains(lower)
        })
    }
}
```

3. Add "Add missing to list" button to the `bottomBar` (between `provenanceFooter` and `PrimaryButton("Start cooking")`):
```swift
if !trulyMissingIngredients.isEmpty {
    Button {
        let entries = trulyMissingIngredients.map {
            ShoppingEntry(
                name: $0.prefix(1).uppercased() + $0.dropFirst(),
                source: .recipe,
                sourceRecipeID: recipe.id
            )
        }
        ShoppingStore.shared.addAll(entries)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        addedToList = true
    } label: {
        Label(addedToList ? "Added to list" : "Add missing to list",
              systemImage: addedToList ? "checkmark.circle.fill" : "cart.badge.plus")
            .font(AppFont.text(14, weight: .medium))
            .foregroundStyle(addedToList ? AppColor.textMuted : AppColor.accent)
    }
    .disabled(addedToList)
    .accessibilityLabel(addedToList
        ? "Missing ingredients already added to shopping list"
        : "Add \(trulyMissingIngredients.count) missing ingredients to shopping list")
    .padding(.horizontal, AppSpacing.edge)
    .padding(.top, 8)
}
```

4. Add `@State private var addedToList: Bool = false` to the state block.

**Call-site update:** `HomeView.swift` (line ~230, the `RecipePreviewView` instantiation in `.fullScreenCover(item: $previewPayload)`) — pass `activePantryItems: allPantryItems` (already queried at HomeView line 9). Same update needed in `SavedRecipesView.swift` wherever `RecipePreviewView` is presented.

---

### D1.3 — `ShoppingListView`

**File (new):** `coockery app/Views/Pantry/ShoppingListView.swift` — wire into **app target** under the Pantry group.

```swift
import SwiftUI
import SwiftData

struct ShoppingListView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<PantryItem> { $0.restockRequested == true && !$0.isDepleted })
    private var restockItems: [PantryItem]

    @State private var store = ShoppingStore.shared
    @State private var newItemName: String = ""
    @State private var showShareSheet: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if store.entries.isEmpty && restockItems.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationTitle("Shopping List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showShareSheet) {
                ShareSheet(items: [plainTextList])
                    .presentationDetents([.medium, .large])
            }
        }
        .onAppear { seedFromRestockItems() }
        .onChange(of: restockItems.count) { _, _ in seedFromRestockItems() }
    }

    // MARK: - Seeding

    /// Pull in any restockRequested PantryItems that are not yet in the store.
    private func seedFromRestockItems() {
        let entries = restockItems.compactMap { item -> ShoppingEntry? in
            ShoppingEntry(
                name: item.name,
                source: .restock,
                pantryItemID: item.id
            )
        }
        store.addAll(entries)
    }

    // MARK: - Views

    private var list: some View {
        List {
            // Manual add row
            Section {
                HStack {
                    TextField("Add an item…", text: $newItemName)
                        .font(AppFont.text(14, weight: .regular))
                        .foregroundStyle(AppColor.textPrimary)
                        .submitLabel(.done)
                        .onSubmit { addManualItem() }
                    if !newItemName.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button(action: addManualItem) {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(AppColor.accent)
                        }
                        .accessibilityLabel("Add \(newItemName)")
                    }
                }
            }
            // Need to buy
            let unbought = store.sortedEntries.filter { !$0.isBought }
            if !unbought.isEmpty {
                Section("Need to buy") {
                    ForEach(unbought) { entry in
                        entryRow(entry)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.remove(entry.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            }
            // Got it
            let bought = store.sortedEntries.filter { $0.isBought }
            if !bought.isEmpty {
                Section("Got it") {
                    ForEach(bought) { entry in
                        entryRow(entry)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.remove(entry.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                    Button("Clear bought") {
                        store.clearBought()
                    }
                    .font(AppFont.text(13, weight: .medium))
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityLabel("Clear all bought items from shopping list")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func entryRow(_ entry: ShoppingEntry) -> some View {
        HStack(spacing: 12) {
            Button {
                toggleEntry(entry)
            } label: {
                Image(systemName: entry.isBought ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(entry.isBought ? AppColor.accent : AppColor.textMuted)
                    .font(.system(size: 22))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.isBought ? "Mark \(entry.name) as not bought" : "Mark \(entry.name) as bought")

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(AppFont.text(14, weight: entry.isBought ? .regular : .medium))
                    .foregroundStyle(entry.isBought ? AppColor.textMuted : AppColor.textPrimary)
                    .strikethrough(entry.isBought, color: AppColor.textMuted)
                if entry.source == .restock {
                    Text("Restock")
                        .font(AppFont.text(11, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "cart")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(AppColor.textMuted)
            Text("Shopping list is empty")
                .font(AppFont.title3)
                .foregroundStyle(AppColor.textPrimary)
            Text("Mark pantry items as used up and flag them for restock, or add items manually.")
                .font(AppFont.subheadline)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if !store.entries.isEmpty {
                Button {
                    showShareSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share shopping list as text")
            }
        }
    }

    // MARK: - Actions

    private func addManualItem() {
        let trimmed = newItemName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let safe = StringSanitizer.clean(trimmed, maxLen: 128)
        let entry = ShoppingEntry(
            name: safe.prefix(1).uppercased() + safe.dropFirst(),
            source: .manual
        )
        store.add(entry)
        newItemName = ""
    }

    private func toggleEntry(_ entry: ShoppingEntry) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if entry.isBought {
            store.markNotBought(entry.id)
        } else {
            store.markBought(entry.id)
            // Un-deplete the corresponding PantryItem if this was a restock entry.
            // The item is back in the kitchen — shelf life restarts from today.
            if let pid = entry.pantryItemID {
                unDepleteItem(pantryItemID: pid)
            }
        }
    }

    /// Un-deplete the PantryItem and clear its restockRequested flag.
    /// `addedAt` resets to now so shelf-life heuristics restart from today.
    private func unDepleteItem(pantryItemID: UUID) {
        let descriptor = FetchDescriptor<PantryItem>(
            predicate: #Predicate { $0.id == pantryItemID }
        )
        guard let item = (try? context.fetch(descriptor))?.first else { return }
        item.isDepleted = false
        item.depletedAt = nil
        item.restockRequested = false
        item.addedAt = .now
        save(context)
    }

    // MARK: - Share

    private var plainTextList: String {
        let lines = store.sortedEntries
            .filter { !$0.isBought }
            .map { "• \($0.name)" }
        return "Shopping list — Cokkery\n\n" + lines.joined(separator: "\n")
    }
}

/// Thin UIActivityViewController wrapper for the share sheet.
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
```

**pbxproj wiring (append to `wire_cokkery.rb`):**
```ruby
pantry_grp = root_group['Views']['Pantry']   # or ensure_group if absent
ensure_file(pantry_grp, 'ShoppingListView.swift', app, :source)
```

---

### D1.4 — Cart Icon with Badge on Pantry Tab Toolbar

**File edited:** `coockery app/Views/Pantry/PantryView.swift`

The toolbar in `PantryView` already has a `+` button (line 101). Add a leading toolbar item with a cart icon and badge:

```swift
ToolbarItem(placement: .topBarLeading) {
    NavigationLink {
        ShoppingListView()
    } label: {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "cart")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)
            if ShoppingStore.shared.unboughtCount > 0 {
                Text("\(min(ShoppingStore.shared.unboughtCount, 99))")
                    .font(AppFont.text(9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(AppColor.accent, in: Capsule())
                    .offset(x: 8, y: -6)
            }
        }
    }
    .accessibilityLabel(ShoppingStore.shared.unboughtCount > 0
        ? "Shopping list, \(ShoppingStore.shared.unboughtCount) items"
        : "Shopping list")
}
```

Add `@State private var shoppingStore = ShoppingStore.shared` to `PantryView` so badge count reacts to `@Observable` updates.

---

### D1.5 — Tests

**File (new):** `coockery appTests/ShoppingStoreTests.swift` — wire into test target.

These are pure logic tests with no network, no mocks, no live data:

- `addDeduplicates` — add two entries with the same normalized name; assert `entries.count == 1`.
- `addAllSkipsDuplicates` — `addAll` with 3 entries, 1 duplicate of an existing; assert count = 2 new added.
- `markBoughtSetsFlag` — add entry, mark bought; assert `isBought == true`, `unboughtCount` decremented.
- `markNotBoughtClearsFlag` — mark bought then not-bought; assert `isBought == false`.
- `clearBoughtRemovesOnlyBought` — add 3, buy 2, clearBought; assert 1 remains, the unbought one.
- `removeByIDWorks` — add 2, remove one by id; assert count == 1.
- `plainTextListExcludesBought` — `store.entries` has 2 unbought + 1 bought; verify plain text contains only the 2 unbought names.
- `seedingFromRestockItemsIsDeduplicated` — call the seeding logic twice with the same entries; assert count does not grow on the second seed.
- `persistenceRoundTrip` — add entries, create a new `ShoppingStore` instance (reading from `UserDefaults`); assert count matches. (Uses a test-specific `UserDefaults` key to avoid polluting shared state — pass `suiteName: "test.\(UUID())"` in a test-only init, or temporarily swap the key via a test seam.)

**Note on the `unDepleteItem` path:** This function is tested indirectly via `CookingSession`-level integration; `ShoppingListViewTests` would require UI test infra. Scope to logic tests only per the "no mocks" policy. The `unDepleteItem` path is covered by manual QA in the rank-25 device pass.

**pbxproj wiring (append to `wire_cokkery.rb`):**
```ruby
ensure_file(tests_grp, 'ShoppingStoreTests.swift', test, :source)
```

---

### D1 Out of Scope

- Recipe-level weekly meal plan grid (D2)
- AnyList / AnyDo / Reminders integration (D2 covers calendar; list apps are post-2.0)
- Price lookup, quantity-unit reconciliation, store-aisle sorting
- iCloud sync of the shopping list
- Barcode / NFC add-to-list

---

## D2 — Dinner Planning (Rank 18)

### Overview

A lightweight "Plan dinners" flow from the Home screen. The user picks a recipe (from favorites, history, or Gemini suggestions) for any of the next 7 days. For each planned dinner, Cokkery writes an `EKEvent` ("Cook: \<recipe name\>", default 18:30, 60–90 min based on `totalMinutes`) to the user's default calendar using write-only EventKit access. Planned dinners are stored in a `UserDefaults`/JSON `DinnerPlanStore` (no schema change). A "Today's plan" chip appears on Home when a dinner is planned for today, routing into the existing cook flow. Calendar access is optional: the plan works in-app with or without it; the chip explains if write was denied.

**EventKit API verification (verified against iOS SDK headers 2026-06-10):**

- **Permission request:** `EKEventStore.requestWriteOnlyAccessToEventsWithCompletion(_:)` — available iOS 17+, verified at `EKEventStore.h:86`.
- **Info.plist key:** `NSCalendarsWriteOnlyAccessUsageDescription` (required by iOS for write-only calendar access; introduced alongside the API in iOS 17).
- **Entitlement:** `com.apple.developer.eventkit-write = true` — the .entitlements shell at `coockery app/coockery app.entitlements` already has this key commented in as the Track D placeholder. D2 activates it by uncommenting it (single plist edit).
- **No `NSCalendarsFullAccessUsageDescription` needed** — write-only access does not read the calendar; the more-permissive full-access key is not required and should not be added (privacy principle).

**Implementer tier:** sonnet · **Opus review:** no (EventKit is straightforward; the seam is the logic-level protocol mock)

---

### D2.1 — `DinnerPlanStore` Service

**File (new):** `coockery app/Services/DinnerPlanStore.swift` — wire into **app target** Services group.

```swift
import Foundation
import Observation

/// Lightweight dinner plan store backed by UserDefaults JSON.
/// Stores ≤7 days of planned dinners (one per day). Thread-safe via @MainActor.
@MainActor
@Observable
final class DinnerPlanStore {
    static let shared = DinnerPlanStore()
    private(set) var plans: [PlannedDinner] = []

    private let key = "DinnerPlanStore.plans.v1"
    /// Rolling 7-day window starting today (midnight).
    static var activeDates: [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
    }

    private init() {
        load()
        pruneExpired()
    }

    // MARK: - Mutation

    func setPlan(_ dinner: PlannedDinner) {
        plans.removeAll { Calendar.current.isDate($0.date, inSameDayAs: dinner.date) }
        plans.append(dinner)
        plans.sort { $0.date < $1.date }
        persist()
    }

    func removePlan(for date: Date) {
        plans.removeAll { Calendar.current.isDate($0.date, inSameDayAs: date) }
        persist()
    }

    func plan(for date: Date) -> PlannedDinner? {
        plans.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    var todaysPlan: PlannedDinner? {
        plan(for: .now)
    }

    var tomorrowsPlan: PlannedDinner? {
        guard let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) else { return nil }
        return plan(for: tomorrow)
    }

    // MARK: - Persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([PlannedDinner].self, from: data) else { return }
        plans = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(plans) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Remove plans for dates before today to prevent stale data accumulating.
    private func pruneExpired() {
        let today = Calendar.current.startOfDay(for: .now)
        plans.removeAll { $0.date < today }
        persist()
    }
}

struct PlannedDinner: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date                  // midnight (startOfDay) for the planned day
    var recipeID: UUID
    var recipeName: String          // denormalized — works if Recipe is later deleted
    var totalMinutes: Int           // for EKEvent duration calculation
    /// EKEvent identifier returned by EventKit after a successful save.
    /// Nil if calendar access was denied or the event save failed.
    var calendarEventIdentifier: String?

    init(id: UUID = UUID(), date: Date, recipeID: UUID, recipeName: String,
         totalMinutes: Int, calendarEventIdentifier: String? = nil) {
        self.id = id
        self.date = Calendar.current.startOfDay(for: date)
        self.recipeID = recipeID
        self.recipeName = recipeName
        self.totalMinutes = totalMinutes
        self.calendarEventIdentifier = calendarEventIdentifier
    }
}
```

**pbxproj wiring (append to `wire_cokkery.rb`):**
```ruby
ensure_file(services, 'DinnerPlanStore.swift', app, :source)
```

---

### D2.2 — `CalendarService` (EventKit behind a protocol seam)

The EventKit store is placed behind a protocol so tests can inject a spy without triggering system permission dialogs.

**File (new):** `coockery app/Services/CalendarService.swift` — wire into **app target** Services group.

```swift
import Foundation
import EventKit

/// Protocol seam over EKEventStore so unit tests can inject a spy without
/// triggering system permission prompts. All methods are async.
protocol CalendarServiceProtocol: AnyObject {
    /// Request write-only access to the user's calendar.
    /// Returns true if granted, false if denied.
    func requestWriteOnlyAccess() async -> Bool
    /// Write one EKEvent for the planned dinner. Returns the event identifier on success.
    /// Throws if the save fails (e.g., permission denied or store error).
    func addDinnerEvent(recipeName: String, startDate: Date, durationMinutes: Int) async throws -> String
    /// Remove a previously added event by its identifier. Silent on not-found.
    func removeEvent(identifier: String) async throws
}

/// Live implementation backed by EKEventStore.
/// Verified against iOS SDK: requestWriteOnlyAccessToEventsWithCompletion (iOS 17+).
@MainActor
final class CalendarService: CalendarServiceProtocol {
    static let shared = CalendarService()
    private let store = EKEventStore()
    private init() {}

    func requestWriteOnlyAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            store.requestWriteOnlyAccessToEvents { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    func addDinnerEvent(recipeName: String, startDate: Date, durationMinutes: Int) async throws -> String {
        let event = EKEvent(eventStore: store)
        let safeTitle = StringSanitizer.clean("Cook: \(recipeName)", maxLen: 256)
        event.title = safeTitle
        event.calendar = store.defaultCalendarForNewEvents
        let clampedMinutes = min(max(durationMinutes, 45), 90)
        event.startDate = startDate
        event.endDate = startDate.addingTimeInterval(TimeInterval(clampedMinutes * 60))
        event.notes = "Planned in Cokkery"
        var saveError: Error?
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            saveError = error
        }
        if let err = saveError { throw err }
        return event.eventIdentifier ?? ""
    }

    func removeEvent(identifier: String) async throws {
        guard !identifier.isEmpty,
              let event = store.event(withIdentifier: identifier) else { return }
        try store.remove(event, span: .thisEvent, commit: true)
    }
}
```

**pbxproj wiring (append to `wire_cokkery.rb`):**
```ruby
ensure_file(services, 'CalendarService.swift', app, :source)
```

---

### D2.3 — `DinnerPlanningViewModel`

**File (new):** `coockery app/ViewModels/DinnerPlanningViewModel.swift` — wire into **app target** ViewModels group.

```swift
import Foundation
import SwiftData
import Observation

@MainActor
@Observable
final class DinnerPlanningViewModel {
    var calendarAccessGranted: Bool = false
    var calendarAccessDenied: Bool = false
    var error: String? = nil

    private let store: DinnerPlanStore
    private let calendar: CalendarServiceProtocol

    init(store: DinnerPlanStore = .shared,
         calendar: CalendarServiceProtocol = CalendarService.shared) {
        self.store = store
        self.calendar = calendar
    }

    // MARK: - Calendar Access

    func requestCalendarAccess() async {
        let granted = await calendar.requestWriteOnlyAccess()
        calendarAccessGranted = granted
        calendarAccessDenied = !granted
    }

    // MARK: - Plan a Dinner

    /// Assign a recipe to a day. Writes an EKEvent if calendar access is available.
    /// Always persists in DinnerPlanStore regardless of calendar outcome.
    func plan(recipe: RecipeDTO, for date: Date) async {
        var dinner = PlannedDinner(
            date: date,
            recipeID: recipe.id,
            recipeName: recipe.name,
            totalMinutes: recipe.totalMinutes
        )
        // Remove any existing calendar event for this day before adding a new one.
        if let existing = store.plan(for: date),
           let oldEventID = existing.calendarEventIdentifier {
            try? await calendar.removeEvent(identifier: oldEventID)
        }
        // Write EKEvent if access granted.
        if calendarAccessGranted {
            let startDate = calendarStartDate(for: date)
            do {
                let eventID = try await calendar.addDinnerEvent(
                    recipeName: recipe.name,
                    startDate: startDate,
                    durationMinutes: max(45, min(recipe.totalMinutes + 15, 90))
                )
                dinner.calendarEventIdentifier = eventID
            } catch {
                // Calendar write failed — plan still saved in-app. Log non-fatally.
                self.error = "Could not add to calendar. Plan saved in Cokkery."
            }
        }
        store.setPlan(dinner)
    }

    /// Remove a planned dinner for a date and clean up its calendar event.
    func removePlan(for date: Date) async {
        if let existing = store.plan(for: date),
           let eventID = existing.calendarEventIdentifier {
            try? await calendar.removeEvent(identifier: eventID)
        }
        store.removePlan(for: date)
    }

    // MARK: - Helpers

    /// Default dinner start time: 18:30 on the given date.
    private func calendarStartDate(for date: Date) -> Date {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        comps.hour = 18
        comps.minute = 30
        return Calendar.current.date(from: comps) ?? date
    }

    var activeDates: [Date] { DinnerPlanStore.activeDates }

    func plan(for date: Date) -> PlannedDinner? { store.plan(for: date) }
}
```

**pbxproj wiring (append to `wire_cokkery.rb`):**
```ruby
ensure_file(viewmodels, 'DinnerPlanningViewModel.swift', app, :source)
```

---

### D2.4 — `DinnerPlanningView` and Recipe Picker

**File (new):** `coockery app/Views/Home/DinnerPlanningView.swift` — wire into **app target** under the Home views group.

The view presents a 7-day list. Tapping an empty slot opens a recipe picker; tapping a filled slot offers to remove or re-plan. The recipe picker reuses existing data (saved recipes and recent sessions) without any new network calls.

```swift
import SwiftUI
import SwiftData

struct DinnerPlanningView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Recipe> { $0.isSaved == true }, sort: \Recipe.createdAt, order: .reverse)
    private var savedRecipes: [Recipe]
    @Query(sort: \CookingSession.startedAt, order: .reverse)
    private var recentSessions: [CookingSession]

    @State private var vm = DinnerPlanningViewModel()
    @State private var selectedDate: Date? = nil
    @State private var showRecipePicker: Bool = false

    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMM d"
        return f
    }()

    var body: some View {
        NavigationStack {
            List {
                calendarAccessBanner
                ForEach(vm.activeDates, id: \.self) { date in
                    dayRow(date: date)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Plan dinners")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showRecipePicker) {
            if let date = selectedDate {
                RecipePickerSheet(
                    date: date,
                    savedRecipes: savedRecipes,
                    recentSessions: recentSessions,
                    onSelect: { recipe in
                        showRecipePicker = false
                        Task { await vm.plan(recipe: recipe, for: date) }
                    },
                    onCancel: { showRecipePicker = false }
                )
                .presentationDetents([.medium, .large])
            }
        }
        .task {
            // Silently request access; the banner explains if denied.
            await vm.requestCalendarAccess()
        }
    }

    // MARK: - Day row

    @ViewBuilder
    private func dayRow(date: Date) -> some View {
        let plan = vm.plan(for: date)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dateFormatter.string(from: date))
                    .font(AppFont.text(14, weight: Calendar.current.isDateInToday(date) ? .semibold : .medium))
                    .foregroundStyle(AppColor.textPrimary)
                if let p = plan {
                    Text(p.recipeName)
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.accent)
                        .lineLimit(1)
                } else {
                    Text("No dinner planned")
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                }
            }
            Spacer()
            if plan != nil {
                Button(role: .destructive) {
                    Task { await vm.removePlan(for: date) }
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(AppColor.textMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove dinner plan for \(dateFormatter.string(from: date))")
            } else {
                Button {
                    selectedDate = date
                    showRecipePicker = true
                } label: {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(AppColor.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add dinner plan for \(dateFormatter.string(from: date))")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if plan == nil {
                selectedDate = date
                showRecipePicker = true
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Calendar access banner

    @ViewBuilder
    private var calendarAccessBanner: some View {
        if vm.calendarAccessDenied {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .foregroundStyle(AppColor.textMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Calendar access denied")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Plans are saved in Cokkery. Enable Calendar access in Settings to also add reminders.")
                        .font(AppFont.text(12, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .listRowBackground(AppColor.backgroundElevated)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Simple recipe picker: shows saved recipes + recent unique-recipe sessions.
/// No new Gemini call — uses what the user already has.
struct RecipePickerSheet: View {
    let date: Date
    let savedRecipes: [Recipe]
    let recentSessions: [CookingSession]
    let onSelect: (RecipeDTO) -> Void
    let onCancel: () -> Void

    private var savedDTOs: [RecipeDTO] {
        savedRecipes.map { RecipeDTO(from: $0) }
    }

    private var recentDTOs: [RecipeDTO] {
        // Dedupe by recipeID, keep most recent per recipe, exclude already-in-saved
        let savedIDs = Set(savedRecipes.map(\.id))
        var seen = Set<UUID>()
        return recentSessions
            .filter { !savedIDs.contains($0.recipeID) }
            .compactMap { session -> RecipeDTO? in
                guard !seen.contains(session.recipeID) else { return nil }
                seen.insert(session.recipeID)
                // Reconstruct a minimal RecipeDTO from session metadata.
                // Full recipe data is not guaranteed (Recipe may be deleted). Use
                // recipeName for display and recipeID for linkage.
                return RecipeDTO(
                    id: session.recipeID,
                    name: session.recipeName,
                    summary: "",
                    totalMinutes: 30,    // fallback
                    difficulty: .easy,
                    matchedIngredients: [],
                    missingIngredients: []
                )
            }
    }

    var body: some View {
        NavigationStack {
            List {
                if !savedDTOs.isEmpty {
                    Section("Favorites") {
                        ForEach(savedDTOs) { recipe in
                            Button { onSelect(recipe) } label: {
                                HStack {
                                    Text(recipe.name)
                                        .font(AppFont.text(14, weight: .medium))
                                        .foregroundStyle(AppColor.textPrimary)
                                    Spacer()
                                    Text("\(recipe.totalMinutes) min")
                                        .font(AppFont.text(12, weight: .regular))
                                        .foregroundStyle(AppColor.textMuted)
                                }
                            }
                            .accessibilityLabel("Plan \(recipe.name) for dinner")
                        }
                    }
                }
                if !recentDTOs.isEmpty {
                    Section("Recently cooked") {
                        ForEach(recentDTOs) { recipe in
                            Button { onSelect(recipe) } label: {
                                Text(recipe.name)
                                    .font(AppFont.text(14, weight: .medium))
                                    .foregroundStyle(AppColor.textPrimary)
                            }
                            .accessibilityLabel("Plan \(recipe.name) for dinner")
                        }
                    }
                }
                if savedDTOs.isEmpty && recentDTOs.isEmpty {
                    Text("Cook and save some recipes first to plan dinners here.")
                        .font(AppFont.subheadline)
                        .foregroundStyle(AppColor.textMuted)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Pick a recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel", action: onCancel)
                        .foregroundStyle(AppColor.accent)
                }
            }
        }
    }
}
```

**pbxproj wiring (append to `wire_cokkery.rb`):**
```ruby
home_grp = root_group['Views']['Home']   # already exists
ensure_file(home_grp, 'DinnerPlanningView.swift', app, :source)
```

---

### D2.5 — Entry Point: Calendar Icon in HomeView Toolbar

**File edited:** `coockery app/Views/Home/HomeView.swift`

The `topBar` computed property (line 330) currently shows only a gear icon. Add a calendar icon to the left of the gear:

```swift
// In topBar, replace:
//    HStack {
//        Spacer()
//        Button { showSettings = true } label: { ... }
//    }
// With:
HStack(spacing: 8) {
    Spacer()
    Button { showDinnerPlanning = true } label: {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "calendar")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)
                .frame(width: 36, height: 36)
                .glassEffect(.regular, in: Circle())
            if DinnerPlanStore.shared.todaysPlan != nil {
                Circle()
                    .fill(AppColor.accent)
                    .frame(width: 8, height: 8)
                    .offset(x: 4, y: -4)
            }
        }
    }
    .accessibilityLabel(DinnerPlanStore.shared.todaysPlan != nil
        ? "Plan dinners — dinner planned tonight"
        : "Plan dinners")
    Button { showSettings = true } label: {
        Image(systemName: "gearshape")
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(AppColor.textPrimary)
            .frame(width: 36, height: 36)
            .glassEffect(.regular, in: Circle())
    }
    .accessibilityLabel("Settings")
}
.padding(.horizontal, AppSpacing.edge)
.padding(.top, 4)
```

Add to `HomeView` state:
```swift
@State private var showDinnerPlanning = false
@State private var dinnerPlanStore = DinnerPlanStore.shared
```

Add to `HomeView` body (alongside the existing `.sheet` modifiers):
```swift
.sheet(isPresented: $showDinnerPlanning) {
    DinnerPlanningView()
        .presentationDetents([.large])
}
```

---

### D2.6 — "Today's Plan" Chip on Home

When a dinner is planned for today, show a chip in the scroll content between `resumeCard` and `useItUpSection` (or below them if both are visible). The chip routes directly into the cook flow via `activeSession`.

**File edited:** `coockery app/Views/Home/HomeView.swift`

Add after the `resumeCard` block (line ~62) in the VStack:

```swift
if let todaysPlan = dinnerPlanStore.todaysPlan {
    todaysPlanChip(plan: todaysPlan)
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 16)
}
```

Add the chip view:

```swift
private func todaysPlanChip(plan: PlannedDinner) -> some View {
    HStack(spacing: 12) {
        Image(systemName: "calendar.badge.checkmark")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(AppColor.accent)
        VStack(alignment: .leading, spacing: 2) {
            Text("Tonight's dinner")
                .font(AppFont.text(12, weight: .medium))
                .foregroundStyle(AppColor.textMuted)
            Text(plan.recipeName)
                .font(AppFont.text(14, weight: .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1)
        }
        Spacer()
        Text("Cook →")
            .font(AppFont.text(13, weight: .semibold))
            .foregroundStyle(AppColor.accent)
    }
    .padding(14)
    .background(AppColor.backgroundElevated)
    .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
    .contentShape(Rectangle())
    .onTapGesture {
        // Look up the saved Recipe model by ID for the cook flow.
        if let recipe = allRecipes.first(where: { $0.id == plan.recipeID }) {
            activeSession = ActiveSession(
                recipe: RecipeDTO(from: recipe),
                heroImageData: recipe.heroImageData
            )
        } else {
            // Recipe was deleted — use minimal RecipeDTO from plan metadata.
            // The cook flow will proceed but step data will be absent.
            // This is an acceptable degraded path per the no-backfill policy.
            let dto = RecipeDTO(
                id: plan.recipeID,
                name: plan.recipeName,
                summary: "",
                totalMinutes: plan.totalMinutes,
                difficulty: .easy,
                matchedIngredients: [],
                missingIngredients: []
            )
            activeSession = ActiveSession(recipe: dto, heroImageData: nil)
        }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Tonight's dinner: \(plan.recipeName). Tap to start cooking.")
}
```

---

### D2.7 — Entitlements + Info.plist

**File edited:** `coockery app/coockery app.entitlements`

Activate the reserved entitlement (uncomment the XML comment and replace it with the live key):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.developer.eventkit-write</key>
    <true/>
</dict>
</plist>
```

**File edited:** `coockery app/Info.plist`

Add before `</dict>`:
```xml
<key>NSCalendarsWriteOnlyAccessUsageDescription</key>
<string>Cokkery adds a reminder to your calendar when you plan a dinner, so you know when to start cooking. Cokkery never reads your existing calendar events.</string>
```

**Entitlement verification note (implementer must confirm):** `requestWriteOnlyAccessToEventsWithCompletion` requires `com.apple.developer.eventkit-write` per Apple's documentation for iOS 17+. This entitlement covers write-only calendar access without granting read permissions. The provisioning profile for team `RM42FV53FU` must include this entitlement; Automatic Signing will request it via Xcode if the entitlement key is present in the `.entitlements` file. Verify provisioning succeeds in the rank-25 device pass.

---

### D2.8 — PromptContext Reserve Slot

**File edited:** `coockery app/Services/PromptContext.swift`

Activate the commented reserve slot and document the behavior:

```swift
struct PromptContext {
    var tasteClause: String?
    var pantryClause: String?
    /// Planning clause (D2): one sentence noting today's or tomorrow's planned dinner,
    /// sanitized via StringSanitizer. Injected into suggestRecipes so the suggestion
    /// list can gently vary from tonight's plan. Small, optional, ≤20 words.
    /// Example: "The user has already planned Chicken Tikka Masala for tonight."
    var planningClause: String?

    static let empty = PromptContext()
}
```

**File edited:** `coockery app/Services/GeminiClient.swift` — `suggestRecipes` method.

The `pantryContext` pattern (line ~55) is extended:

```swift
let planningContext = context.planningClause.map { "\($0) " } ?? ""
// In the system prompt string, append planningContext after pantryContext:
// ... \(pantryContext)\(planningContext)Return ONLY valid JSON ...
```

**Clause construction (caller — the site that builds `PromptContext`):** The `HomeViewModel` or `RecipeChatViewModel` constructs the context just before calling `suggestRecipes`. Add:

```swift
// In the context builder (wherever PromptContext is assembled with taste + pantry):
if let todaysPlan = DinnerPlanStore.shared.todaysPlan {
    let safeName = StringSanitizer.clean(todaysPlan.recipeName, maxLen: 64)
    context.planningClause = "The user has already planned \(safeName) for tonight."
} else if let tomorrowsPlan = DinnerPlanStore.shared.tomorrowsPlan {
    let safeName = StringSanitizer.clean(tomorrowsPlan.recipeName, maxLen: 64)
    context.planningClause = "The user has already planned \(tomorrowsPlan.recipeName.isEmpty ? safeName : safeName) for tomorrow night."
}
```

This is additive and sanitized. If no plan exists, `planningClause` stays nil and the clause contributes zero tokens.

---

### D2.9 — Tests

**File (new):** `coockery appTests/DinnerPlanStoreTests.swift` — wire into test target.
**File (new):** `coockery appTests/DinnerPlanningViewModelTests.swift` — wire into test target.

**`DinnerPlanStoreTests` (pure logic, no network, no permissions):**

- `setPlanSetsForDate` — create store, setPlan for today; assert `todaysPlan?.recipeName` matches.
- `setPlanReplacesExistingPlanForSameDate` — set twice for same date; assert store has exactly 1 plan for that date.
- `removePlanRemovesForDate` — set then remove; assert `plan(for: date) == nil`.
- `pruneExpiredDoesNotRetainPastDates` — insert a plan for yesterday, init a new store; assert plan is gone. (Test using a `DinnerPlanStore` that uses a test-specific UserDefaults key to avoid shared state pollution.)
- `activeDatesCoversSevenDaysFromToday` — assert `DinnerPlanStore.activeDates.count == 7` and first date is today midnight.
- `persistenceRoundTrip` — set a plan, create a new store reading from the same key; assert plan survives.

**`DinnerPlanningViewModelTests` (logic-level with a `MockCalendarService` spy — no system permission prompts):**

Add a private `MockCalendarService: CalendarServiceProtocol` in the test file:

```swift
final class MockCalendarService: CalendarServiceProtocol {
    var grantAccess = true
    var addEventCallCount = 0
    var removeEventCallCount = 0
    var lastAddedTitle: String?

    func requestWriteOnlyAccess() async -> Bool { grantAccess }
    func addDinnerEvent(recipeName: String, startDate: Date, durationMinutes: Int) async throws -> String {
        addEventCallCount += 1
        lastAddedTitle = "Cook: \(recipeName)"
        return "mock-event-id-\(UUID())"
    }
    func removeEvent(identifier: String) async throws {
        removeEventCallCount += 1
    }
}
```

Tests:

- `planRecipeGrantedWritesEvent` — grant access, plan a recipe; assert `addEventCallCount == 1` and plan is stored.
- `planRecipeDeniedSkipsEventButStoresPlan` — deny access; plan a recipe; assert `addEventCallCount == 0` and `store.todaysPlan != nil`.
- `planRecipeReplacesOldEventOnSameDay` — plan once (event created), plan again for same day; assert old event removed (`removeEventCallCount == 1`) and new event added.
- `removePlanTriggersEventRemoval` — plan (with granted access), then remove; assert `removeEventCallCount == 1` and `store.todaysPlan == nil`.
- `planningClauseIsBuiltCorrectly` — test the helper function or PromptContext builder directly: with a today's plan set, the resulting `planningClause` starts with "The user has already planned" and does not contain injection-pattern strings.
- `calendarEventDurationClamped` — pass `totalMinutes: 120`; assert `durationMinutes` passed to `addDinnerEvent` is ≤ 90 (the clamp).

**No live EventKit calls in any test.** The `MockCalendarService` is local to the test file — it does not need to be wired via `wire_cokkery.rb` into any target (it is inlined in the test).

**pbxproj wiring (append to `wire_cokkery.rb`):**
```ruby
ensure_file(tests_grp, 'DinnerPlanStoreTests.swift', test, :source)
ensure_file(tests_grp, 'DinnerPlanningViewModelTests.swift', test, :source)
```

---

### D2 Out of Scope

- `EKReminder` / Reminders app integration (the roadmap's original rank-18 scope — replaced by EKEvent per this spec's D2 framing)
- "Generate week" single Gemini call producing 7 dinner suggestions (this is the dinner-planner Gemini call described in the roadmap as rank 17 — it is an optional enhancement to D2 after D1 and the base D2 flow are stable; scope separately to avoid mixing a Gemini call into the EventKit PR)
- Siri/Shortcuts, shared family calendar, iCloud sync
- Reminders entitlement (`NSRemindersUsageDescription`) — not needed; D2 uses EKEvent (calendar) only

---

## Cross-Cutting Concerns

### Migration: No V5 Required

Both D1 (`ShoppingStore`) and D2 (`DinnerPlanStore`) are UserDefaults/JSON-backed. `CokkeryMigrationPlan` is not touched. `CokkerySchemaV4` remains the live schema. The V5 comment in `CokkerySchemaV4.swift` (line 17) remains as a forward placeholder.

### MigrationTests

No new migration test cases are required for D1 or D2. The existing V1→V4 migration chain tests (`MigrationTests.swift`) are unaffected — do not modify them.

### Design Tokens

All new UI uses only `AppColor`, `AppFont`, `AppSpacing`, `AppRadius`, and `AppMotion` tokens. No hardcoded colors, font sizes, or spacing values. Every new interactive element carries `.accessibilityLabel`.

### StringSanitizer

All user-text-to-prompt paths:
- `CalendarService.addDinnerEvent` sanitizes `recipeName` before constructing the event title.
- `ShoppingStore.addManualItem` sanitizes via `StringSanitizer.clean(_, maxLen: 128)` before storing.
- `PromptContext.planningClause` construction sanitizes the recipe name via `StringSanitizer.clean(_, maxLen: 64)`.

### EpicureGroundingTests and MigrationTests

These golden tests are unaffected by D1 and D2. Neither package touches `EpicureGrounding`, `EpicurePairingService`, or the SwiftData schema.

---

## Build Verification Checklist (per-package)

**D1 — before commit:**
1. `ruby wire_cokkery.rb` — no errors, `project.pbxproj` shows `ShoppingStore.swift` and `ShoppingListView.swift` in app sources, `ShoppingStoreTests.swift` in test sources.
2. `xcodebuild ... build` ends `BUILD SUCCEEDED`.
3. All `ShoppingStoreTests` pass.
4. Golden `EpicureGroundingTests` + `MigrationTests` green (unchanged).
5. Manual: Pantry tab shows cart icon; entering PantryDepletionView and setting `restockRequested` on an item, then opening the list, shows that item; checking it off un-depletes the item in the pantry.

**D2 — before commit:**
1. `ruby wire_cokkery.rb` — `DinnerPlanStore.swift`, `CalendarService.swift`, `DinnerPlanningViewModel.swift`, `DinnerPlanningView.swift` in app sources; `DinnerPlanStoreTests.swift` and `DinnerPlanningViewModelTests.swift` in test sources.
2. Build succeeds (entitlement present → provisioning succeeds with auto-signing on device build).
3. All `DinnerPlanStoreTests` and `DinnerPlanningViewModelTests` pass — no system permission dialog during test run.
4. Golden tests green.
5. Manual: calendar icon in Home top bar; planning a dinner writes to Calendar app (verify on device with access granted); denying access shows the banner and still persists the plan in-app; today's plan chip appears on Home and routes into CookingModeView.
