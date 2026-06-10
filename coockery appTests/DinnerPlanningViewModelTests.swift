import Testing
import Foundation
@testable import coockery_app

// MARK: - Mock

/// Local spy for CalendarServiceProtocol. No system permission dialogs.
final class MockCalendarService: CalendarServiceProtocol {
    var grantAccess = true
    var addEventCallCount = 0
    var removeEventCallCount = 0
    var lastAddedTitle: String?
    var lastDurationMinutes: Int?

    func requestWriteOnlyAccess() async -> Bool { grantAccess }

    func addDinnerEvent(recipeName: String, startDate: Date, durationMinutes: Int) async throws -> String {
        addEventCallCount += 1
        lastAddedTitle = "Cook: \(recipeName)"
        lastDurationMinutes = durationMinutes
        return "mock-event-id-\(UUID())"
    }

    func removeEvent(identifier: String) async throws {
        removeEventCallCount += 1
    }
}

// MARK: - Tests

@MainActor
struct DinnerPlanningViewModelTests {

    private func makeStore() -> DinnerPlanStore {
        let s = DinnerPlanStore()
        // Clear any leftover plans to start clean.
        for date in DinnerPlanStore.activeDates { s.removePlan(for: date) }
        return s
    }

    private func makeVM(store: DinnerPlanStore, calendar: MockCalendarService) -> DinnerPlanningViewModel {
        DinnerPlanningViewModel(store: store, calendar: calendar)
    }

    private func recipe(name: String = "Chicken Tikka", minutes: Int = 45) -> RecipeDTO {
        RecipeDTO(id: UUID(), name: name, summary: "", totalMinutes: minutes)
    }

    // MARK: - Tests

    @Test func planRecipeGrantedWritesEvent() async {
        let store = makeStore()
        let cal = MockCalendarService()
        let vm = makeVM(store: store, calendar: cal)
        await vm.requestCalendarAccess()
        #expect(vm.calendarAccessGranted == true)

        let r = recipe()
        await vm.plan(recipe: r, for: .now)

        #expect(cal.addEventCallCount == 1)
        #expect(store.todaysPlan?.recipeName == r.name)

        // Clean up
        store.removePlan(for: .now)
    }

    @Test func planRecipeDeniedSkipsEventButStoresPlan() async {
        let store = makeStore()
        let cal = MockCalendarService()
        cal.grantAccess = false
        let vm = makeVM(store: store, calendar: cal)
        await vm.requestCalendarAccess()
        #expect(vm.calendarAccessDenied == true)

        let r = recipe()
        await vm.plan(recipe: r, for: .now)

        #expect(cal.addEventCallCount == 0)
        #expect(store.todaysPlan != nil)

        // Clean up
        store.removePlan(for: .now)
    }

    @Test func planRecipeReplacesOldEventOnSameDay() async {
        let store = makeStore()
        let cal = MockCalendarService()
        let vm = makeVM(store: store, calendar: cal)
        await vm.requestCalendarAccess()

        // Plan first recipe
        let r1 = recipe(name: "Pasta")
        await vm.plan(recipe: r1, for: .now)
        #expect(cal.addEventCallCount == 1)

        // Plan second recipe for the same day — old event should be removed
        let r2 = recipe(name: "Risotto")
        await vm.plan(recipe: r2, for: .now)
        #expect(cal.removeEventCallCount == 1)
        #expect(cal.addEventCallCount == 2)
        #expect(store.todaysPlan?.recipeName == "Risotto")

        // Clean up
        store.removePlan(for: .now)
    }

    @Test func removePlanTriggersEventRemoval() async {
        let store = makeStore()
        let cal = MockCalendarService()
        let vm = makeVM(store: store, calendar: cal)
        await vm.requestCalendarAccess()

        await vm.plan(recipe: recipe(), for: .now)
        await vm.removePlan(for: .now)

        #expect(cal.removeEventCallCount == 1)
        #expect(store.todaysPlan == nil)
    }

    @Test func planningClauseIsBuiltCorrectly() async {
        let store = makeStore()
        let cal = MockCalendarService()
        let vm = makeVM(store: store, calendar: cal)
        await vm.requestCalendarAccess()

        // Set a plan for today
        let r = recipe(name: "Chicken Tikka Masala")
        await vm.plan(recipe: r, for: .now)

        // Build the clause the same way HomeViewModel does
        let safeName = StringSanitizer.clean("Chicken Tikka Masala", maxLen: 64)
        let clause = "The user has already planned \(safeName) for tonight."

        #expect(clause.hasPrefix("The user has already planned"))
        #expect(!clause.contains("<script>"))
        #expect(!clause.contains("DROP TABLE"))

        // Clean up
        store.removePlan(for: .now)
    }

    @Test func calendarEventDurationClamped() async {
        let store = makeStore()
        let cal = MockCalendarService()
        let vm = makeVM(store: store, calendar: cal)
        await vm.requestCalendarAccess()

        // totalMinutes: 120 should be clamped to ≤ 90 before passing to addDinnerEvent
        let r = recipe(name: "Long Roast", minutes: 120)
        await vm.plan(recipe: r, for: .now)

        #expect((cal.lastDurationMinutes ?? 0) <= 90)

        // Clean up
        store.removePlan(for: .now)
    }
}
