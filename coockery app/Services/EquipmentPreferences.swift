import Foundation
import Observation

/// The kitchen appliances a user can have. Used at onboarding to scope recipe suggestions
/// to dishes the user can actually cook, and editable later in Settings.
enum CookingEquipment: String, CaseIterable, Identifiable, Codable {
    case gasStove
    case induction
    case electricStove
    case oven
    case microwave
    case airFryer
    case pressureCooker
    case slowCooker
    case grill

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gasStove:        return "Gas stove"
        case .induction:       return "Induction"
        case .electricStove:   return "Electric stove"
        case .oven:            return "Oven"
        case .microwave:       return "Microwave"
        case .airFryer:        return "Air fryer"
        case .pressureCooker:  return "Pressure cooker"
        case .slowCooker:      return "Slow cooker"
        case .grill:           return "Grill"
        }
    }

    var systemImage: String {
        switch self {
        case .gasStove:        return "flame"
        case .induction:       return "circle.grid.cross"
        case .electricStove:   return "bolt"
        case .oven:            return "oven"
        case .microwave:       return "microwave"
        case .airFryer:        return "wind"
        case .pressureCooker:  return "gauge.medium"
        case .slowCooker:      return "timer"
        case .grill:           return "flame.fill"
        }
    }
}

/// UserDefaults-backed store of which appliances the user has, plus a flag for whether
/// they've completed the first-launch onboarding. Used everywhere from the onboarding view
/// to the Settings card to the AI suggest prompts.
@MainActor
@Observable
final class EquipmentPreferences {
    static let shared = EquipmentPreferences()

    private let equipmentKey = "EquipmentPreferences.enabled"
    private let onboardedKey = "EquipmentPreferences.hasOnboarded"

    /// The set of appliances the user has access to.
    var enabled: Set<CookingEquipment> {
        didSet { persistEnabled() }
    }
    /// `true` once the user has completed first-launch onboarding. Persists across launches.
    var hasOnboarded: Bool {
        didSet { UserDefaults.standard.set(hasOnboarded, forKey: onboardedKey) }
    }

    private init() {
        // Load enabled set
        if let data = UserDefaults.standard.data(forKey: equipmentKey),
           let stored = try? JSONDecoder().decode([CookingEquipment].self, from: data) {
            self.enabled = Set(stored)
        } else {
            // Sensible defaults for the home cook — stovetop + oven cover most recipes.
            self.enabled = [.gasStove, .oven]
        }
        self.hasOnboarded = UserDefaults.standard.bool(forKey: onboardedKey)
    }

    func toggle(_ equipment: CookingEquipment) {
        if enabled.contains(equipment) {
            enabled.remove(equipment)
        } else {
            enabled.insert(equipment)
        }
    }

    /// Sentence fragment for use in AI prompts, e.g. "induction, microwave, and air fryer".
    /// Returns nil when the set is empty — callers should omit the equipment clause entirely.
    var promptDescription: String? {
        guard !enabled.isEmpty else { return nil }
        let names = enabled.sorted(by: { $0.rawValue < $1.rawValue }).map { $0.displayName.lowercased() }
        switch names.count {
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default:
            let head = names.dropLast().joined(separator: ", ")
            let tail = names.last ?? ""
            return "\(head), and \(tail)"
        }
    }

    private func persistEnabled() {
        if let data = try? JSONEncoder().encode(Array(enabled)) {
            UserDefaults.standard.set(data, forKey: equipmentKey)
        }
    }

    /// Thread-safe / actor-free read of the equipment prompt fragment, suitable for use from
    /// non-MainActor contexts (specifically the API client methods that run on the cooperative
    /// thread pool). Reads UserDefaults directly so it doesn't need to touch the @MainActor
    /// in-memory `enabled` set. Returns nil when no equipment is enabled.
    nonisolated static func currentPromptDescription() -> String? {
        let key = "EquipmentPreferences.enabled"
        guard let data = UserDefaults.standard.data(forKey: key),
              let stored = try? JSONDecoder().decode([CookingEquipment].self, from: data),
              !stored.isEmpty else { return nil }
        let names = stored.sorted(by: { $0.rawValue < $1.rawValue }).map { $0.displayName.lowercased() }
        switch names.count {
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default:
            let head = names.dropLast().joined(separator: ", ")
            let tail = names.last ?? ""
            return "\(head), and \(tail)"
        }
    }
}
