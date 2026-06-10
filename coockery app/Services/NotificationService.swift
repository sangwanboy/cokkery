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

    // MARK: - Pantry expiry warnings (C2)

    /// Schedule morning (9am) expiry warnings for pantry items expiring within 2 days.
    /// Capped at 3 scheduled notifications at once — the rest are badges only (visible via
    /// the aging tier badge in PantryView). Cancels any previously scheduled pantry-expiry
    /// notifications before rescheduling.
    /// Call from PantryView.onAppear and after any pantry mutation.
    ///
    /// Copy policy: "Use soon," never "Expires today" — these are heuristics, not guarantees.
    func schedulePantryExpiryWarnings(items: [PantryItem]) async {
        guard await ensureAuthorization() else { return }
        let center = UNUserNotificationCenter.current()

        // Cancel all existing pantry-expiry notifications first
        let pending = await center.pendingNotificationRequests()
        let pantryIDs = pending.filter { $0.identifier.hasPrefix("ck.pantry.expiry.") }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pantryIDs)

        // Find items expiring within 2 days, sorted by urgency
        let calendar = Calendar.current
        let urgentItems = items
            .filter { item in
                guard !item.isDepleted, let days = item.daysUntilExpiry else { return false }
                return days >= 0 && days <= 2
            }
            .sorted { ($0.daysUntilExpiry ?? Int.max) < ($1.daysUntilExpiry ?? Int.max) }
            .prefix(3)   // cap at 3

        for item in urgentItems {
            let content = UNMutableNotificationContent()
            content.title = "Use soon: \(item.name)"
            content.body = "It's been in your pantry a while. Tap for recipe ideas."
            content.sound = .none  // silent — informational only, not urgent

            // Schedule for 9am today if before 9am, otherwise skip (item expires soon enough)
            var components = calendar.dateComponents([.year, .month, .day], from: .now)
            components.hour = 9
            components.minute = 0
            components.second = 0
            guard let fireDate = calendar.date(from: components),
                  fireDate.timeIntervalSinceNow > 0 else { continue }
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate),
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: "ck.pantry.expiry.\(item.id.uuidString)",
                content: content,
                trigger: trigger
            )
            try? await center.add(request)
        }
    }

    /// Cancel all pantry-expiry notifications for a depleted or deleted item.
    func cancelPantryExpiryNotification(for item: PantryItem) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: ["ck.pantry.expiry.\(item.id.uuidString)"]
        )
    }
}
