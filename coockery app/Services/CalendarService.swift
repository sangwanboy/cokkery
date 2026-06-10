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
/// Verified against iOS SDK: requestWriteOnlyAccessToEvents (iOS 17+).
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
