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

        // 3. Category: use draftItemsFromLastCapture as a single-item proxy to call
        //    the private categoryFromName method — avoids duplicating the keyword table.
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
