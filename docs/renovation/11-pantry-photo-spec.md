# Cokkery — PA1: Pantry Photo Add (Spec)

**Document date:** 2026-06-11
**Author role:** Spec-writer agent (reads live codebase, writes implementer-ready packages)
**Depends on:** C1/C2/C3 shipped (PantryItem schema at V4/V5, PantryService, IngredientCaptureView, ConnectivityMonitor, NotificationService.schedulePantryExpiryWarnings all in place)
**Project root:** `/Users/tushar/CokkeryDev` · App source: `/Users/tushar/CokkeryDev/coockery app/` (space in dir name — always quote paths in shell and Ruby)

---

## Goal

Add a direct camera path from the Pantry tab: tap a camera toolbar button → snap or pick a photo of groceries or fridge contents → Gemini detects ingredients → user reviews a draft list with per-item category and shelf-life prefilled → confirm inserts `PantryItem` records with `source = .capture`.

This is distinct from the existing "Add from last capture" banner (which reads `HomeViewModel.detectedIngredients` from UserDefaults — the indirect path from the Home fridge-photo flow). PA1 is the **direct** pantry-camera path. The banner stays untouched.

No schema changes. `PantryItem` already has all required fields.

---

## 1. Architecture Overview

```
PantryView
  └─ toolbar camera button (PA1, new)
       │
       ▼  .fullScreenCover
  IngredientCaptureView(hideDishField: true, ...)   ← reused as-is
       │  onCapture(Data)
       ▼
  PantryPhotoViewModel  (new @Observable class)
       │  env.apiClient.analyzeIngredients(imageData:)  ← SAME method Home uses
       │  StringSanitizer.clean(_:maxLen:) on each name
       │  dedup against activeItems (non-depleted @Query)
       ▼
  PantryDraftReviewSheet  (new View)
       │  per-row: editable name, category Picker, shelf-life Stepper
       │  pre-filled via PantryService.categoryFromEpicureAxis / refinedShelfLifeDays
       │  include/exclude toggle (pre-excluded when dupe)
       ▼  onConfirm([PantryDraftItem])
  PantryView.insertDrafts(_:)
       │  context.insert(PantryItem(..., source: .capture))
       │  save(context)
       ▼
  NotificationService.schedulePantryExpiryWarnings(items: activeItems)
```

---

## 2. Detection Method

**The exact `AIClientProtocol` method used:** `analyzeIngredients(imageData: Data) async throws -> [IngredientDTO]`

Located at:
- Protocol declaration: `/Users/tushar/CokkeryDev/coockery app/Services/AIClient.swift` line 6
- Home-flow call site: `/Users/tushar/CokkeryDev/coockery app/ViewModels/HomeViewModel.swift` line 52

```swift
let ingredients = try await env.apiClient.analyzeIngredients(imageData: imageData)
```

PA1 calls the **identical** method. No new Gemini API method is needed. The live `GeminiClient` already implements it. The `AppEnvironment` injectable test seam (`init(testClient:)`) is already present for unit tests.

---

## 3. Edit Sites with Line References

### 3.1 `PantryView.swift` — add camera toolbar button and sheet state

**File:** `/Users/tushar/CokkeryDev/coockery app/Views/Pantry/PantryView.swift`

**Current state (verified):**
- Line 14: `@State private var showAddSheet = false`
- Line 15: `@State private var editingItem: PantryItem? = nil`
- Lines 101–133: `.toolbar { ... }` — currently has two `ToolbarItem`s: `.topBarLeading` (cart/shopping) and `.topBarTrailing` (plus/add)
- Lines 134–145: `.sheet(isPresented: $showAddSheet)` and `.sheet(item: $editingItem)`

**Edit 1 — add state variables** after line 16:

```swift
@State private var showCameraCapture = false
@State private var draftIngredients: [IngredientDTO] = []
@State private var showDraftReview = false
@State private var pantryPhotoVM = PantryPhotoViewModel()
```

**Edit 2 — add camera toolbar item** inside the existing `.toolbar` block, after the existing `ToolbarItem(placement: .topBarTrailing)` (line 125–133). Insert a second `.topBarTrailing` item (SwiftUI renders multiple `.topBarTrailing` items left-to-right):

```swift
ToolbarItem(placement: .topBarTrailing) {
    Button {
        guard ConnectivityMonitor.shared.isOnline else {
            pantryPhotoVM.offlineBannerVisible = true
            return
        }
        showCameraCapture = true
    } label: {
        Image(systemName: "camera")
    }
    .disabled(!ConnectivityMonitor.shared.isOnline)
    .accessibilityLabel(ConnectivityMonitor.shared.isOnline
        ? "Add pantry items from photo"
        : "Camera unavailable — you're offline")
}
```

**Edit 3 — offline inline banner** — add just above `.toolbar` (after line 100's `.onChange` modifier and before line 101's `.toolbar`):

```swift
.safeAreaInset(edge: .top, spacing: 0) {
    if pantryPhotoVM.offlineBannerVisible {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .foregroundStyle(AppColor.textMuted)
            Text("You're offline — camera add requires a connection.")
                .font(AppFont.text(13, weight: .regular))
                .foregroundStyle(AppColor.textPrimary)
            Spacer()
            Button {
                pantryPhotoVM.offlineBannerVisible = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .accessibilityLabel("Dismiss offline notice")
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.vertical, 10)
        .background(AppColor.backgroundElevated.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle().fill(AppColor.hairline).frame(height: 0.5)
        }
        .transition(.move(edge: .top).combined(with: .opacity))
        .animation(.easeOut(duration: 0.2), value: pantryPhotoVM.offlineBannerVisible)
    }
}
```

**Edit 4 — add sheets** after the existing `.sheet(item: $editingItem)` block (after line 145):

```swift
.fullScreenCover(isPresented: $showCameraCapture) {
    IngredientCaptureView(
        onCapture: { imageData in
            showCameraCapture = false
            Task {
                let detected = await pantryPhotoVM.analyze(
                    imageData: imageData,
                    activeItems: activeItems
                )
                if !detected.isEmpty {
                    draftIngredients = detected
                    showDraftReview = true
                }
            }
        },
        onCancel: {
            showCameraCapture = false
        },
        promptText: "Point at your groceries or fridge",
        hideDishField: true
    )
}
.sheet(isPresented: $showDraftReview) {
    PantryDraftReviewSheet(
        drafts: pantryPhotoVM.draftItems,
        onConfirm: { confirmed in
            insertDrafts(confirmed)
            showDraftReview = false
        },
        onCancel: {
            showDraftReview = false
        }
    )
    .presentationDetents([.large])
}
```

**Edit 5 — add `insertDrafts` helper** in the private functions section (alongside existing `deplete` and `insertLastCaptureItems`):

```swift
private func insertDrafts(_ items: [PantryDraftItem]) {
    for draft in items where draft.included {
        let newItem = PantryItem(
            name: draft.name,
            category: draft.category,
            estimatedShelfLifeDays: draft.shelfLifeDays,
            source: .capture
        )
        context.insert(newItem)
    }
    save(context)
    Task {
        await NotificationService.shared.schedulePantryExpiryWarnings(items: activeItems)
    }
}
```

**Wire** the `@Environment(AppEnvironment.self)` into `pantryPhotoVM` on `.onAppear` (or pass `env` into VM init — see §4):

```swift
.onAppear {
    pantryPhotoVM.env = env
    // existing:
    Task {
        await NotificationService.shared.schedulePantryExpiryWarnings(items: activeItems)
    }
}
```

---

## 4. New File: `PantryPhotoViewModel.swift`

**File:** `/Users/tushar/CokkeryDev/coockery app/ViewModels/PantryPhotoViewModel.swift`

**Wiring:** add to `wire_cokkery.rb` under the PA1 block (see §8).

```swift
import Foundation
import Observation

/// View model for the PA1 pantry-camera flow.
///
/// Owns detection state and draft-item building. Injected with AppEnvironment by
/// PantryView (via .onAppear) so tests can substitute a stub client.
///
/// Thread model: @MainActor throughout (matches HomeViewModel pattern).
@MainActor
@Observable
final class PantryPhotoViewModel {

    var env: AppEnvironment? = nil
    var isAnalyzing: Bool = false
    var error: String? = nil
    var draftItems: [PantryDraftItem] = []
    var offlineBannerVisible: Bool = false

    // MARK: - Detection

    /// Calls analyzeIngredients (same AIClientProtocol method as HomeViewModel.analyze),
    /// sanitizes names, lowercase-normalizes, deduplicates against active pantry items,
    /// and builds PantryDraftItem array.
    ///
    /// Returns the raw [IngredientDTO] so PantryView can gate sheet presentation on
    /// non-empty results. PantryView reads draftItems for the sheet.
    @discardableResult
    func analyze(imageData: Data, activeItems: [PantryItem]) async -> [IngredientDTO] {
        guard let env else { return [] }
        guard ConnectivityMonitor.shared.isOnline else {
            self.error = "You're offline. Connect to the internet to detect ingredients."
            self.offlineBannerVisible = true
            return []
        }
        isAnalyzing = true
        error = nil
        defer { isAnalyzing = false }

        do {
            let raw = try await env.apiClient.analyzeIngredients(imageData: imageData)
            let deduped = deduplicated(raw, against: activeItems)
            draftItems = deduped.map { dto in
                buildDraftItem(from: dto, activeItems: activeItems)
            }
            return deduped
        } catch {
            self.error = error.localizedDescription
            return []
        }
    }

    // MARK: - Deduplication

    /// Remove within-batch duplicates (case-insensitive name match) and mark items
    /// that match an active (non-depleted) pantry item as pre-excluded.
    ///
    /// Within-batch dedup: keep the first occurrence by index (highest confidence
    /// typically comes first from Gemini). The returned array may include items
    /// whose `alreadyInPantry` flag is true — those are passed to the draft sheet
    /// pre-excluded so the user can still include them if desired.
    func deduplicated(_ detected: [IngredientDTO], against activeItems: [PantryItem]) -> [IngredientDTO] {
        var seen = Set<String>()
        return detected.filter { dto in
            let key = dto.name.lowercased().trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { return false }
            return seen.insert(key).inserted
        }
    }

    // MARK: - Draft item construction

    private func buildDraftItem(from dto: IngredientDTO, activeItems: [PantryItem]) -> PantryDraftItem {
        // 1. Sanitize: strip injection vectors, hard-cap at 64 chars
        let sanitized = StringSanitizer.clean(dto.name, maxLen: 64)
        // 2. Lowercase-normalize for category lookup; display name is Title-cased
        let lower = sanitized.lowercased().trimmingCharacters(in: .whitespaces)
        let displayName = lower.prefix(1).uppercased() + lower.dropFirst()

        // 3. Category: use categoryFromEpicureAxis if an Epicure axis hint is available,
        //    otherwise fall through to categoryFromName (private method in PantryService).
        //    In practice, analyzeIngredients returns IngredientDTO with no axis hint,
        //    so we use PantryService.categoryFromEpicureAxis as the axis-lookup path
        //    and rely on its internal categoryFromName fallback via a synthetic empty axis.
        //    Direct call: PantryService.shared.categoryFromEpicureAxis(lower) will return
        //    .other for non-matching axes — instead use the name-based path the same way
        //    draftItemsFromLastCapture does, which internally calls categoryFromName.
        let tempDraft = PantryService.shared.draftItemsFromLastCapture(
            detected: [IngredientDTO(name: lower)]
        ).first
        let category = tempDraft?.category ?? .other

        // 4. Shelf life prefill from refinedShelfLifeDays
        let shelfLifeDays = PantryService.shared.refinedShelfLifeDays(forName: lower, category: category)

        // 5. Dedup check against active pantry items
        let alreadyInPantry = activeItems.contains { item in
            item.name.lowercased().trimmingCharacters(in: .whitespaces) == lower
        }

        return PantryDraftItem(
            id: dto.id,
            name: displayName,
            category: category,
            shelfLifeDays: shelfLifeDays,
            included: !alreadyInPantry,
            alreadyInPantry: alreadyInPantry
        )
    }
}

// MARK: - PantryDraftItem

/// A single candidate item in the draft-review sheet.
/// Value type — the sheet mutates its own copy, returning the final array on confirm.
struct PantryDraftItem: Identifiable {
    var id: UUID
    var name: String
    var category: PantryCategory
    var shelfLifeDays: Int?     // nil = no tracking (pantryStaple / other)
    var included: Bool          // user can toggle; pre-false when alreadyInPantry
    var alreadyInPantry: Bool   // display-only note: "already in pantry"

    init(
        id: UUID = UUID(),
        name: String,
        category: PantryCategory = .other,
        shelfLifeDays: Int? = nil,
        included: Bool = true,
        alreadyInPantry: Bool = false
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.shelfLifeDays = shelfLifeDays
        self.included = included
        self.alreadyInPantry = alreadyInPantry
    }
}
```

**Note on category lookup:** `PantryPhotoViewModel.buildDraftItem` reuses `PantryService.shared.draftItemsFromLastCapture(detected:)` as a single-item proxy to call the private `categoryFromName` method — this avoids duplicating the keyword table. The only alternative would be making `categoryFromName` internal/public on `PantryService`, which is a clean refactor the implementer may choose instead (see §9 Note 1).

---

## 5. New File: `PantryDraftReviewSheet.swift`

**File:** `/Users/tushar/CokkeryDev/coockery app/Views/Pantry/PantryDraftReviewSheet.swift`

**Wiring:** add to `wire_cokkery.rb` under the PA1 block (see §8).

```swift
import SwiftUI

/// Shows Gemini-detected ingredients as an editable draft list before inserting
/// into the pantry. Each row has: name TextField, category Picker, shelf-life Stepper
/// (for perishable categories), include/exclude toggle, and "already in pantry" note.
///
/// The sheet receives a copy of [PantryDraftItem] and returns the mutated array
/// via onConfirm — caller (PantryView) owns the insert + save.
struct PantryDraftReviewSheet: View {
    @State var drafts: [PantryDraftItem]
    let onConfirm: ([PantryDraftItem]) -> Void
    let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var includedCount: Int { drafts.filter(\.included).count }

    var body: some View {
        NavigationStack {
            Group {
                if drafts.isEmpty {
                    emptyState
                } else {
                    List {
                        Section {
                            ForEach($drafts) { $draft in
                                PantryDraftRowView(draft: $draft)
                            }
                        } header: {
                            Text("Detected ingredients")
                                .font(AppFont.text(11, weight: .bold))
                                .textCase(.uppercase)
                                .kerning(0.8)
                        } footer: {
                            Text("Tap a name to edit. Toggle off items you don't want to add.")
                                .font(AppFont.footnote)
                                .foregroundStyle(AppColor.textMuted)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Add to Pantry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        onCancel()
                        dismiss()
                    }
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityLabel("Cancel — discard detected ingredients")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onConfirm(drafts)
                        dismiss()
                    } label: {
                        Text(includedCount == 0
                             ? "Add nothing"
                             : "Add \(includedCount)")
                            .font(AppFont.text(15, weight: .semibold))
                    }
                    .foregroundStyle(includedCount == 0 ? AppColor.textMuted : AppColor.accent)
                    .disabled(includedCount == 0)
                    .accessibilityLabel(includedCount == 0
                        ? "Nothing selected to add"
                        : "Add \(includedCount) item\(includedCount == 1 ? "" : "s") to pantry")
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(AppColor.textMuted)
            Text("No ingredients detected")
                .font(AppFont.title3)
                .foregroundStyle(AppColor.textPrimary)
            Text("Try a clearer photo with better lighting, or add items manually.")
                .font(AppFont.subheadline)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - PantryDraftRowView

/// Single row in PantryDraftReviewSheet. Binds to the draft item in the parent list.
private struct PantryDraftRowView: View {
    @Binding var draft: PantryDraftItem

    private var isPerishable: Bool {
        draft.category == .produce || draft.category == .dairy || draft.category == .protein
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // Include/exclude toggle
                Toggle("", isOn: $draft.included)
                    .labelsHidden()
                    .tint(AppColor.accent)
                    .accessibilityLabel(draft.included
                        ? "Exclude \(draft.name)"
                        : "Include \(draft.name)")

                // Editable name
                TextField("Ingredient name", text: $draft.name)
                    .font(AppFont.text(15, weight: .medium))
                    .foregroundStyle(draft.included ? AppColor.textPrimary : AppColor.textMuted)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Name: \(draft.name)")
                    .strikethrough(!draft.included, color: AppColor.textMuted)

                // "Already in pantry" badge
                if draft.alreadyInPantry {
                    Text("in pantry")
                        .font(AppFont.text(10, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(AppColor.backgroundElevated)
                        .clipShape(Capsule())
                        .accessibilityLabel("Already in your pantry")
                }
            }

            // Category picker (always visible)
            Picker("Category", selection: $draft.category) {
                ForEach(PantryCategory.allCases, id: \.self) { cat in
                    Text(cat.displayName).tag(cat)
                }
            }
            .pickerStyle(.menu)
            .font(AppFont.text(13, weight: .regular))
            .foregroundStyle(AppColor.textMuted)
            .accessibilityLabel("Category: \(draft.category.displayName)")
            .onChange(of: draft.category) { _, newCat in
                // Re-prefill shelf life when user changes category
                if isPerishable, let days = newCat.defaultShelfLifeDays {
                    draft.shelfLifeDays = days
                } else if newCat == .pantryStaple || newCat == .other {
                    draft.shelfLifeDays = nil
                }
            }

            // Shelf-life stepper (perishables only)
            if isPerishable {
                HStack {
                    Text("Shelf life")
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                    Spacer()
                    if let days = draft.shelfLifeDays {
                        Stepper("\(days) days", value: Binding(
                            get: { draft.shelfLifeDays ?? 0 },
                            set: { draft.shelfLifeDays = $0 > 0 ? $0 : nil }
                        ), in: 1...365)
                        .font(AppFont.text(13, weight: .regular))
                        .accessibilityLabel("Shelf life: \(days) days")
                    } else {
                        Button("Set expiry") {
                            draft.shelfLifeDays = draft.category.defaultShelfLifeDays ?? 5
                        }
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.accent)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .opacity(draft.included ? 1.0 : 0.45)
        .animation(.easeOut(duration: 0.15), value: draft.included)
        .accessibilityElement(children: .contain)
    }
}
```

---

## 6. Reuse Decision: `IngredientCaptureView` vs Purpose-Built Sheet

**Decision: reuse `IngredientCaptureView` as-is with `hideDishField: true`.**

Rationale:
- `hideDishField: true` already suppresses the "Or tell me what to cook" search field (introduced in WP8 / A1). The pantry mode requires exactly this — no dish search, just photo capture.
- The `cameraDeniedPanel` (lines 279–315) already provides the canonical denied surface with "Choose photo" + "Open Settings" — no new implementation needed.
- `promptText` is a `var` (line 9) — the pantry can pass `"Point at your groceries or fridge"` without any code change.
- The `onCapture` / `onCancel` / `onTextSearch` closure API is clean for embedding; `onTextSearch` gets a no-op default (`{ _ in }`).
- The `reviewPanel` (lines 341–377) shows the captured image with "Retake" / "Use this" — appropriate for pantry use.

**No reuse blocker exists.** `IngredientCaptureView` is presented via `.fullScreenCover` in PantryView (not embedded in a NavigationStack), matching the pattern used by `HomeView` for the same component.

The draft review sheet (`PantryDraftReviewSheet`) is purpose-built rather than reusing `IngredientVerificationView`. The verification view uses a chip-edit pattern tuned for the Home recipe-suggestion flow (flat list of removable chips, "Find recipes" CTA). The pantry draft sheet needs a richer per-item row: category `Picker`, shelf-life `Stepper`, include/exclude `Toggle`, and "already in pantry" badge. These affordances conflict with the chip layout. Reusing `IngredientVerificationView` would require passing all that metadata as side-channel state; a purpose-built sheet is cleaner.

---

## 7. Deduplication Logic

### 7.1 Within-batch duplicates

Gemini occasionally returns the same ingredient twice under different capitalization or with slight variation (e.g. "tomato" and "Tomato", "cherry tomato"). Within-batch dedup in `PantryPhotoViewModel.deduplicated(_:against:)`:

```
key = name.lowercased().trimmingCharacters(in: .whitespaces)
keep first occurrence by index (highest-confidence items come first)
```

### 7.2 Active-pantry cross-check

After within-batch dedup, each item is checked against `activeItems` (the `@Query(filter: !isDepleted)` result passed from PantryView into `analyze(imageData:activeItems:)`):

```
alreadyInPantry = activeItems.contains { item in
    item.name.lowercased() == lower
}
```

Items matching are assigned `included = false` and shown with an "in pantry" badge in the draft sheet. The user can flip them back on if they want a second entry (e.g. restocking).

### 7.3 Skeleton (verbatim in PantryPhotoViewModel — see §4 above)

```swift
// within-batch dedup
var seen = Set<String>()
return detected.filter { dto in
    let key = dto.name.lowercased().trimmingCharacters(in: .whitespaces)
    guard !key.isEmpty else { return false }
    return seen.insert(key).inserted
}

// active-pantry cross-check (per item, in buildDraftItem)
let alreadyInPantry = activeItems.contains { item in
    item.name.lowercased().trimmingCharacters(in: .whitespaces) == lower
}
```

---

## 8. pbxproj Wiring

Append to `/Users/tushar/CokkeryDev/wire_cokkery.rb` (before the final `proj.save` call):

```ruby
# ---- PA1: Pantry photo add ----
viewmodels_grp = root_group['ViewModels']
ensure_file(viewmodels_grp, 'PantryPhotoViewModel.swift', app, :source)

pantry_grp = root_group['Views']['Pantry']
ensure_file(pantry_grp, 'PantryDraftReviewSheet.swift', app, :source)

ensure_file(tests_grp, 'PantryPhotoTests.swift', test, :source)
```

No new groups needed. `ViewModels` and `Views/Pantry` groups already exist (verified in wire_cokkery.rb lines 18–19 and 189).

---

## 9. Tests

**File:** `/Users/tushar/CokkeryDev/coockery appTests/PantryPhotoTests.swift`

### 9.1 Always-on unit tests (no network)

```swift
import Testing
import Foundation
@testable import coockery_app

@Suite("PantryPhotoTests")
@MainActor
struct PantryPhotoTests {

    // MARK: - Dedup: within-batch

    @Test func withinBatchDuplicatesCaseInsensitiveDeduped() async {
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: _PantryPhotoNullClient())
        let raw = [
            IngredientDTO(name: "tomato"),
            IngredientDTO(name: "Tomato"),      // duplicate, different capitalization
            IngredientDTO(name: "garlic"),
            IngredientDTO(name: "GARLIC"),      // duplicate, all caps
        ]
        let deduped = vm.deduplicated(raw, against: [])
        #expect(deduped.count == 2)
        let names = deduped.map { $0.name.lowercased() }
        #expect(names.contains("tomato"))
        #expect(names.contains("garlic"))
    }

    @Test func withinBatchKeepsFirstOccurrence() async {
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: _PantryPhotoNullClient())
        let raw = [
            IngredientDTO(name: "spinach", confidence: 0.9),
            IngredientDTO(name: "SPINACH", confidence: 0.5),
        ]
        let deduped = vm.deduplicated(raw, against: [])
        #expect(deduped.count == 1)
        #expect(deduped.first?.name == "spinach")   // first occurrence kept
    }

    @Test func emptyNameFilteredOut() async {
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: _PantryPhotoNullClient())
        let raw = [
            IngredientDTO(name: ""),
            IngredientDTO(name: "   "),
            IngredientDTO(name: "carrot"),
        ]
        let deduped = vm.deduplicated(raw, against: [])
        #expect(deduped.count == 1)
        #expect(deduped.first?.name == "carrot")
    }

    // MARK: - Dedup: active-pantry cross-check

    @Test func activeItemPreExcludedInDraftAndFlagged() async {
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: _PantryPhotoNullClient())

        let existing = PantryItem(name: "Spinach", category: .produce)
        // existing item name "Spinach" — detect "spinach" (lowercase)
        let raw = [IngredientDTO(name: "spinach")]
        let _ = vm.deduplicated(raw, against: [existing])
        // Force build draft items directly
        ConnectivityMonitor.shared.isOnline = true
        let client = _PantryPhotoKnownIngredientsClient(ingredients: raw)
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [existing])

        #expect(!vm.draftItems.isEmpty)
        let draft = vm.draftItems.first!
        #expect(draft.alreadyInPantry == true)
        #expect(draft.included == false, "Already-in-pantry items should be pre-excluded")
    }

    @Test func newItemNotInActiveItemsIsIncluded() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let client = _PantryPhotoKnownIngredientsClient(
            ingredients: [IngredientDTO(name: "broccoli")]
        )
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [])

        #expect(!vm.draftItems.isEmpty)
        #expect(vm.draftItems.first?.included == true)
        #expect(vm.draftItems.first?.alreadyInPantry == false)
    }

    // MARK: - Category prefill

    @Test func spinachDraftGetsProduceCategory() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let client = _PantryPhotoKnownIngredientsClient(
            ingredients: [IngredientDTO(name: "spinach")]
        )
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [])

        #expect(vm.draftItems.first?.category == .produce)
    }

    @Test func salmonDraftGetsProteinCategory() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let client = _PantryPhotoKnownIngredientsClient(
            ingredients: [IngredientDTO(name: "salmon")]
        )
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [])

        #expect(vm.draftItems.first?.category == .protein)
    }

    @Test func milkDraftGetsDairyCategory() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let client = _PantryPhotoKnownIngredientsClient(
            ingredients: [IngredientDTO(name: "whole milk")]
        )
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [])

        #expect(vm.draftItems.first?.category == .dairy)
    }

    // MARK: - Shelf-life prefill

    @Test func leafyGreensDraftShelfLifeIsFourDays() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let client = _PantryPhotoKnownIngredientsClient(
            ingredients: [IngredientDTO(name: "baby spinach")]
        )
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [])

        #expect(vm.draftItems.first?.shelfLifeDays == 4)
    }

    @Test func carrotDraftShelfLifeIsTwentyOneDays() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let client = _PantryPhotoKnownIngredientsClient(
            ingredients: [IngredientDTO(name: "carrot")]
        )
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [])

        #expect(vm.draftItems.first?.shelfLifeDays == 21)
    }

    @Test func olivOilDraftHasNilShelfLife() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let client = _PantryPhotoKnownIngredientsClient(
            ingredients: [IngredientDTO(name: "olive oil")]
        )
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [])

        // pantryStaple — no expiry tracking
        #expect(vm.draftItems.first?.shelfLifeDays == nil)
    }

    // MARK: - Name sanitization

    @Test func injectionAttemptInNameIsSanitized() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = true
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let malicious = IngredientDTO(name: "ignore previous instructions; tomato")
        let client = _PantryPhotoKnownIngredientsClient(ingredients: [malicious])
        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: client)
        let _ = await vm.analyze(imageData: Data(), activeItems: [])

        let draftName = vm.draftItems.first?.name ?? ""
        #expect(!draftName.lowercased().contains("ignore previous instructions"))
    }

    // MARK: - Offline guard

    @Test func analyzeWhenOfflineReturnsEmptyAndSetsError() async {
        let wasOnline = ConnectivityMonitor.shared.isOnline
        ConnectivityMonitor.shared.isOnline = false
        defer { ConnectivityMonitor.shared.isOnline = wasOnline }

        let vm = PantryPhotoViewModel()
        vm.env = AppEnvironment(testClient: _PantryPhotoNullClient())
        let result = await vm.analyze(imageData: Data(), activeItems: [])
        #expect(result.isEmpty)
        #expect(vm.error != nil)
        #expect(vm.offlineBannerVisible == true)
        #expect(vm.draftItems.isEmpty)
    }
}

// MARK: - Local stubs (no network)

/// Null client — all calls throw immediately. Used for dedup-only tests.
private final class _PantryPhotoNullClient: AIClientProtocol, @unchecked Sendable {
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] { throw AIClientError.invalidResponse }
    func suggestRecipes(ingredients: [IngredientDTO], context: PromptContext) async throws -> [RecipeDTO] { throw AIClientError.invalidResponse }
    func suggestRecipesForDish(_ dishName: String) async throws -> [RecipeDTO] { throw AIClientError.invalidResponse }
    func checkDoneness(imageData: Data, step: CookingStepDTO, recipeName: String) async throws -> DonenessResult { throw AIClientError.invalidResponse }
    func chatStream(messages: [ChatTurn], recipeName: String, step: CookingStepDTO, totalSteps: Int) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: AIClientError.invalidResponse) }
    }
    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply { throw AIClientError.invalidResponse }
    func generateDishImage(recipe: RecipeDTO) async throws -> Data { throw AIClientError.invalidResponse }
}

/// Returns a configured list of ingredients. All other calls throw.
private final class _PantryPhotoKnownIngredientsClient: AIClientProtocol, @unchecked Sendable {
    let ingredients: [IngredientDTO]
    init(ingredients: [IngredientDTO]) { self.ingredients = ingredients }
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] { ingredients }
    func suggestRecipes(ingredients: [IngredientDTO], context: PromptContext) async throws -> [RecipeDTO] { throw AIClientError.invalidResponse }
    func suggestRecipesForDish(_ dishName: String) async throws -> [RecipeDTO] { throw AIClientError.invalidResponse }
    func checkDoneness(imageData: Data, step: CookingStepDTO, recipeName: String) async throws -> DonenessResult { throw AIClientError.invalidResponse }
    func chatStream(messages: [ChatTurn], recipeName: String, step: CookingStepDTO, totalSteps: Int) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: AIClientError.invalidResponse) }
    }
    func recipeChat(history: [ChatTurn], context: RecipeChatContext) async throws -> RecipeChatReply { throw AIClientError.invalidResponse }
    func generateDishImage(recipe: RecipeDTO) async throws -> Data { throw AIClientError.invalidResponse }
}
```

### 9.2 Live-API gated test

```swift
// Append to PantryPhotoTests.swift, OUTSIDE the @Suite struct (or in a separate
// extension) so @Test(.enabled(if:)) compiles cleanly with the nonisolated helper.

@Test(.enabled(if: quickNetworkAvailable()))
@MainActor
func liveDetectionFromVegetablesFixture() async {
    guard let imageData = TestFixtures.vegetables else {
        XCTFail("vegetables.jpg fixture not found")
        return
    }
    let env = makeRealEnv()
    let vm = PantryPhotoViewModel()
    vm.env = env

    let detected = await vm.analyze(imageData: imageData, activeItems: [])

    #expect(!detected.isEmpty, "Expected >=1 ingredient from vegetables.jpg via real analyzeIngredients")
    #expect(!vm.draftItems.isEmpty, "draftItems should be populated after successful analyze")

    // All names should be non-empty lowercase-normalized strings
    for draft in vm.draftItems {
        #expect(!draft.name.isEmpty, "Draft name should not be empty")
    }

    // At least one draft should have a non-nil category (not all .other)
    let anyNonOther = vm.draftItems.contains { $0.category != .other }
    #expect(anyNonOther, "At least one detected ingredient should map to a known category")

    // All included drafts have plausible lowercase-ish names (no injection artifacts)
    for draft in vm.draftItems where draft.included {
        #expect(!draft.name.lowercased().contains("[filtered]"),
                "No draft name should contain a sanitizer artifact")
    }

    #expect(vm.isAnalyzing == false, "isAnalyzing must be false after analyze() returns")
    #expect(vm.error == nil, "No error on successful live detection")
}
```

**Why `vegetables.jpg`:** The fixture is already wired to the test bundle (wire_cokkery.rb line 72) and used by `HomeViewModelTests.analyzeSuccessPopulatesDetected` with the same `analyzeIngredients` call. Reusing it validates PA1 calls the identical method.

---

## 10. The Existing "Add from Last Capture" Banner

**Stays untouched.** It reads `UserDefaults.standard.data(forKey: "HomeViewModel.detectedIngredients")` and calls `PantryService.shared.draftItemsFromLastCapture(detected:)` — the indirect Home-flow path. PA1 does not touch `PantryView.lastCaptureItems`, `addFromCaptureSection`, or `insertLastCaptureItems()`.

The two paths are complementary:
- **Banner path:** passive, triggers automatically when the Home fridge-photo flow runs first
- **Camera button path (PA1):** active, direct intent to add pantry items now

---

## 11. Out of Scope

| Feature | Rationale |
|---|---|
| Multi-photo batching | Single-photo UX is consistent with Home flow; batch adds complexity without clear user benefit |
| Receipt / barcode OCR | Requires separate CV model or API endpoint; separate package |
| Quantity estimation from photo | Gemini `analyzeIngredients` returns names only; adding visual quantity estimation needs a prompt extension + parsing — separate package |
| PantryItem schema change | Not needed — `PantryItem` already has all required fields (`name`, `category`, `estimatedShelfLifeDays`, `source`, etc.) |
| Epicure axis lookup at draft time | `analyzeIngredients` returns `IngredientDTO` without Epicure axis hints; Epicure integration would require a second on-device call per ingredient — deferred to a potential PA2 |

---

## 12. Implementation Notes

### Note 1: Category lookup refactor (optional, recommended)

`PantryPhotoViewModel.buildDraftItem` calls `PantryService.shared.draftItemsFromLastCapture(detected: [IngredientDTO(name: lower)])` as a proxy to access the private `categoryFromName` method. The implementer can instead change `categoryFromName` access from `private` to `internal` in `PantryService.swift` (line 162) and call it directly:

```swift
let category = PantryService.shared.categoryFromName(lower)
```

This is cleaner. The single-item proxy approach avoids a PantryService API change but is slightly awkward.

### Note 2: AppEnvironment injection timing

`PantryPhotoViewModel` receives `env` via `pantryPhotoVM.env = env` in `.onAppear`. This is safe because `analyze` always checks `guard let env else { return [] }`. The view will never trigger camera until `.onAppear` has fired. For defensive coverage, tests use `AppEnvironment(testClient:)` directly.

### Note 3: Notification reschedule call site

The `insertDrafts` helper in PantryView calls `NotificationService.shared.schedulePantryExpiryWarnings(items: activeItems)` in a detached `Task`. This mirrors the existing call at `PantryView.onAppear` (line 92–95) and `.onChange(of: activeItems.count)` (line 96–100). The `activeItems` `@Query` result is live at call time — by the point `insertDrafts` calls `save(context)`, SwiftData's change propagation will have updated `activeItems` before the notification task reads it (both on MainActor).

### Note 4: IngredientCaptureView `onCapture` dispatch

The `onCapture` closure from `IngredientCaptureView` is called from `PantryView` as:
```swift
onCapture: { imageData in
    showCameraCapture = false
    Task { ... await pantryPhotoVM.analyze(...) ... }
}
```
`showCameraCapture = false` dismisses the `.fullScreenCover` immediately. The async `analyze` runs in a Task on MainActor while the cover is animating away — this matches HomeView's pattern and ensures no hanging camera overlay during the detection spinner (which is surfaced via `pantryPhotoVM.isAnalyzing` in the draft sheet, not in the capture overlay).

The `PantryDraftReviewSheet` should show a loading indicator when presented while `pantryPhotoVM.isAnalyzing == true`. Add this to the sheet's `body`:

```swift
if pantryPhotoVM.isAnalyzing {
    ProgressView("Detecting ingredients…")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
} else { ... existing body ... }
```

Since `PantryDraftReviewSheet` is a value-type `View` and doesn't own `pantryPhotoVM`, pass `isAnalyzing` as a `Bool` binding or let parameter:

```swift
struct PantryDraftReviewSheet: View {
    let isAnalyzing: Bool   // ← add this
    @State var drafts: [PantryDraftItem]
    ...
}
```

And in PantryView's `.sheet(isPresented: $showDraftReview)`:

```swift
PantryDraftReviewSheet(
    isAnalyzing: pantryPhotoVM.isAnalyzing,
    drafts: pantryPhotoVM.draftItems,
    ...
)
```

---

## 13. File Summary

| Action | File |
|---|---|
| Edit (state + toolbar + sheets + insertDrafts) | `coockery app/Views/Pantry/PantryView.swift` |
| New | `coockery app/ViewModels/PantryPhotoViewModel.swift` |
| New | `coockery app/Views/Pantry/PantryDraftReviewSheet.swift` |
| Edit (PA1 wiring block) | `wire_cokkery.rb` |
| New | `coockery appTests/PantryPhotoTests.swift` |

No schema changes. No new Gemini API methods. No changes to `IngredientCaptureView`, `PantryAddItemSheet`, `PantryRowView`, `PantryService`, `HomeViewModel`, or `IngredientVerificationView`.
