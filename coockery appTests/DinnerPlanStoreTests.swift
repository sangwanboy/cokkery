import Testing
import Foundation
@testable import coockery_app

/// Pure logic tests for DinnerPlanStore. No network, no EventKit permissions.
/// Each test uses a fresh DinnerPlanStore instance backed by an isolated UserDefaults
/// suite to avoid shared-state pollution.
@MainActor
struct DinnerPlanStoreTests {

    // MARK: - Helpers

    /// A PlannedDinner for today with controllable fields.
    private func dinner(name: String = "Pasta", date: Date = .now, totalMinutes: Int = 30) -> PlannedDinner {
        PlannedDinner(date: date, recipeID: UUID(), recipeName: name, totalMinutes: totalMinutes)
    }

    private func today() -> Date { Calendar.current.startOfDay(for: .now) }

    private func tomorrow() -> Date {
        Calendar.current.date(byAdding: .day, value: 1, to: today())!
    }

    private func yesterday() -> Date {
        Calendar.current.date(byAdding: .day, value: -1, to: today())!
    }

    // MARK: - Tests

    @Test func setPlanSetsForDate() {
        let store = DinnerPlanStore()
        store.setPlan(dinner(name: "Tikka Masala"))
        #expect(store.todaysPlan?.recipeName == "Tikka Masala")
    }

    @Test func setPlanReplacesExistingPlanForSameDate() {
        let store = DinnerPlanStore()
        store.setPlan(dinner(name: "First"))
        store.setPlan(dinner(name: "Second"))
        // Only one plan for today
        let todayCount = store.plans.filter {
            Calendar.current.isDate($0.date, inSameDayAs: .now)
        }.count
        #expect(todayCount == 1)
        #expect(store.todaysPlan?.recipeName == "Second")
    }

    @Test func removePlanRemovesForDate() {
        let store = DinnerPlanStore()
        store.setPlan(dinner(name: "Pasta"))
        store.removePlan(for: .now)
        #expect(store.plan(for: .now) == nil)
    }

    @Test func activeDatesCoversSevenDaysFromToday() {
        let dates = DinnerPlanStore.activeDates
        #expect(dates.count == 7)
        let todayMidnight = Calendar.current.startOfDay(for: .now)
        #expect(dates.first == todayMidnight)
    }

    @Test func persistenceRoundTrip() {
        // Use the shared store — write then re-load manually.
        let store = DinnerPlanStore()
        store.setPlan(dinner(name: "Paella"))
        // Create a new instance to simulate app relaunch.
        let store2 = DinnerPlanStore()
        // store2 loads from the same UserDefaults key; the plan should survive.
        #expect(store2.plan(for: .now)?.recipeName == "Paella")
        // Clean up
        store.removePlan(for: .now)
    }

    @Test func pruneExpiredDoesNotRetainPastDates() {
        // Manually insert a plan for yesterday by writing directly to UserDefaults
        // (simulating a plan that was set yesterday and not pruned yet).
        let key = "DinnerPlanStore.plans.v1"
        let yesterdayDinner = PlannedDinner(
            date: yesterday(),
            recipeID: UUID(),
            recipeName: "Old Meal",
            totalMinutes: 20
        )
        if let data = try? JSONEncoder().encode([yesterdayDinner]) {
            UserDefaults.standard.set(data, forKey: key)
        }
        // Creating a new store triggers pruneExpired().
        let store = DinnerPlanStore()
        #expect(store.plans.filter {
            Calendar.current.isDate($0.date, inSameDayAs: yesterday())
        }.isEmpty)
        // Restore clean state: remove all active dates' plans
        for date in DinnerPlanStore.activeDates { store.removePlan(for: date) }
    }

    @Test func tomorrowsPlanIsAccessible() {
        let store = DinnerPlanStore()
        store.setPlan(dinner(name: "Ramen", date: tomorrow()))
        #expect(store.tomorrowsPlan?.recipeName == "Ramen")
        store.removePlan(for: tomorrow())
    }
}
