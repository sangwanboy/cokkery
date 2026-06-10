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

    init() { load() }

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

    func load() {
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
