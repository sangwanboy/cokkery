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

    @MainActor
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
