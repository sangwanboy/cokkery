import Foundation
import UserNotifications

final class NotificationService {
    static let shared = NotificationService()
    private init() {}

    func ensureAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func scheduleTimerEnd(identifier: String, fireDate: Date, stepLabel: String?) async {
        guard await ensureAuthorization() else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        let content = UNMutableNotificationContent()
        content.title = "Timer complete"
        content.body = stepLabel.map { "Time's up for \($0)." } ?? "Time's up."
        content.sound = .default

        let interval = fireDate.timeIntervalSinceNow
        guard interval > 0 else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try? await center.add(request)
    }

    func cancel(identifier: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    // MARK: - Daily dinner reminder
    //
    // A once-a-day "what's for dinner?" nudge in the late-afternoon decision window — the
    // moment home cooks actually decide what to make. Opt-in only: callers gate on the user's
    // explicit Settings toggle, and we ask for notification permission at that point (after a
    // deliberate action), never unprompted at first launch.

    /// Stable id so the daily nudge can be rescheduled/cancelled idempotently.
    private static let dinnerReminderID = "cokkery.dinner-reminder"

    /// Schedule (or reschedule) the daily dinner nudge at `hour:minute` (default 17:00 —
    /// the 4–6pm "what's for dinner" window). Returns false if the user declines notifications.
    @discardableResult
    func scheduleDailyDinnerReminder(hour: Int = 17, minute: Int = 0) async -> Bool {
        guard await ensureAuthorization() else { return false }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.dinnerReminderID])

        let content = UNMutableNotificationContent()
        content.title = "What's for dinner?"
        content.body = "Snap what's in your fridge — I'll turn it into dinner, nothing wasted."
        content.sound = .default

        var when = DateComponents()
        when.hour = hour
        when.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        let request = UNNotificationRequest(identifier: Self.dinnerReminderID, content: content, trigger: trigger)
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    func cancelDailyDinnerReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.dinnerReminderID])
    }

    /// Whether the daily dinner nudge is currently scheduled (used to seed the Settings toggle).
    func isDinnerReminderScheduled() async -> Bool {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return pending.contains { $0.identifier == Self.dinnerReminderID }
    }
}
