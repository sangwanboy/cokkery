import Foundation
import SwiftData
import SwiftUI

/// A single ingredient or product the user has at home.
///
/// Category governs shelf-life defaults and grouping in the Pantry UI.
/// Source records how the item entered the pantry (manual add, camera bulk-add,
/// or depletion-triggered restock). The `restockRequested` flag is set by C3's
/// post-cook depletion flow so Track D can seed a shopping list later — no
/// shopping UI ships in Track C.
@Model
final class PantryItem {
    var id: UUID
    var name: String
    var categoryRaw: String         // PantryCategory.rawValue
    var addedAt: Date
    var estimatedShelfLifeDays: Int?  // nil = unknown / doesn't apply
    var quantity: String?             // "2 cups", "1 bunch", "half a bag" — display-only descriptor
    var sourceRaw: String             // PantryItemSource.rawValue
    var restockRequested: Bool        // true = post-cook depletion flow asked user to restock

    // Depletion tracking (soft-delete: depleted items remain in history, not deleted)
    var isDepleted: Bool
    var depletedAt: Date?

    var category: PantryCategory {
        get { PantryCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
    var source: PantryItemSource {
        get { PantryItemSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    /// Estimated expiry date derived at insert time from `addedAt + estimatedShelfLifeDays`.
    /// Returns nil when shelf life is unknown. Computed — not stored — so it stays accurate
    /// if the user edits `estimatedShelfLifeDays` after adding.
    var estimatedExpiryDate: Date? {
        guard let days = estimatedShelfLifeDays else { return nil }
        return Calendar.current.date(byAdding: .day, value: days, to: addedAt)
    }

    /// Convenience: how many days until expiry from today. Negative = already past.
    /// Returns nil when shelf life is unknown.
    var daysUntilExpiry: Int? {
        guard let expiry = estimatedExpiryDate else { return nil }
        return Calendar.current.dateComponents([.day], from: .now, to: expiry).day
    }

    init(
        id: UUID = UUID(),
        name: String,
        category: PantryCategory = .other,
        addedAt: Date = .now,
        estimatedShelfLifeDays: Int? = nil,
        quantity: String? = nil,
        source: PantryItemSource = .manual,
        restockRequested: Bool = false,
        isDepleted: Bool = false,
        depletedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.categoryRaw = category.rawValue
        self.addedAt = addedAt
        self.estimatedShelfLifeDays = estimatedShelfLifeDays
        self.quantity = quantity
        self.sourceRaw = source.rawValue
        self.restockRequested = restockRequested
        self.isDepleted = isDepleted
        self.depletedAt = depletedAt
    }
}

enum PantryCategory: String, CaseIterable, Codable {
    case produce      // fresh produce, herbs
    case dairy        // milk, cheese, yogurt, eggs
    case protein      // meat, fish, tofu, legumes
    case pantryStaple // grains, oils, vinegar, canned goods, spices
    case other

    var displayName: String {
        switch self {
        case .produce: return "Produce"
        case .dairy: return "Dairy & Eggs"
        case .protein: return "Protein"
        case .pantryStaple: return "Pantry Staples"
        case .other: return "Other"
        }
    }

    /// Default shelf life in days for items in this category.
    /// These are conservative kitchen heuristics — intentionally biased toward
    /// shorter estimates so "use soon" warnings appear early.
    /// C2 uses these as defaults; users can override per-item.
    var defaultShelfLifeDays: Int? {
        switch self {
        case .produce: return 5           // leafy greens ~4d, generic produce ~7d, use 5 as default
        case .dairy: return 7
        case .protein: return 3           // fresh meat/fish; conservative
        case .pantryStaple: return nil    // shelf-stable — no expiry default
        case .other: return nil
        }
    }
}

/// Epicure category axes (from epicure_index.json `categories`) inform .produce grouping.
/// The Epicure service reports USDA/flavor category membership; C1 maps the relevant axes
/// to PantryCategory when creating items from camera bulk-add (C3). This mapping lives in
/// PantryService.categoryFromEpicureAxis(_:).
enum PantryItemSource: String, Codable {
    case manual          // user typed name in the add sheet
    case capture         // added via camera bulk-add (C3)
    case depletionRestock  // restockRequested=true after post-cook depletion (C3 → Track D)
}

// MARK: - Aging Tier (C2)

extension PantryItem {
    enum AgingTier: Equatable {
        case fresh         // > 3 days until expiry
        case useSoon       // 1–3 days
        case useNow        // 0 or overdue (days <= 0)
        case unknown       // no shelf-life estimate
    }

    var agingTier: AgingTier {
        guard let days = daysUntilExpiry else { return .unknown }
        if days <= 0  { return .useNow }
        if days <= 3  { return .useSoon }
        return .fresh
    }

    var agingLabel: String? {
        switch agingTier {
        case .fresh:   return nil
        case .useSoon: return "Use soon"
        case .useNow:  return "Use now"
        case .unknown: return nil
        }
    }

    /// Color token for the aging tier badge.
    var agingColor: Color {
        switch agingTier {
        case .fresh, .unknown: return AppColor.textMuted
        case .useSoon:         return Color(hex: "E09C35")   // amber
        case .useNow:          return AppColor.error
        }
    }
}
