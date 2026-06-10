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

    init() {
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

    func load() {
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
