import ActivityKit
import AppIntents
import Foundation

// Compiled into BOTH the app target and the widget target (dual membership via
// PBXFileSystemSynchronizedBuildFileExceptionSet). The widget references these
// intent types from Button(intent:); their perform() bodies execute in the app
// process when the user taps the button.

/// Shared between the app process and the LiveActivityIntent runtime. The
/// CookingViewModel installs handlers in its initializer and clears them on
/// disappear. The intents call into the coordinator after they've already updated
/// the Live Activity (the source of truth); the handler then reads the activity
/// and snaps the in-app TimerService to match.
@MainActor
final class CookingActivityCoordinator {
    static let shared = CookingActivityCoordinator()

    /// Fired by intents AFTER they've updated the Live Activity. The handler should
    /// read `Activity<CookingTimerAttributes>.activities.first` and reconcile
    /// in-app state to match — never the other way around.
    var onActivityStateChanged: (() -> Void)?
    var onRequestDonenessCheck: (() -> Void)?

    private var pendingDonenessCheck = false

    private init() {}

    func notifyActivityStateChanged() {
        onActivityStateChanged?()
    }

    func requestDonenessCheck() {
        if let handler = onRequestDonenessCheck {
            handler()
        } else {
            // App was killed and is being launched by the intent — handler not yet
            // installed. Queue the request and let CookingModeView consume it on appear.
            pendingDonenessCheck = true
        }
    }

    func consumePendingDonenessCheck() -> Bool {
        let p = pendingDonenessCheck
        pendingDonenessCheck = false
        return p
    }

    // Deep-link routing — set by AppEntry.swift's onOpenURL; consumed by HomeView.task.
    private(set) var pendingCookingDeepLink = false

    func requestCookingDeepLink() {
        pendingCookingDeepLink = true
    }

    func consumePendingCookingDeepLink() -> Bool {
        let p = pendingCookingDeepLink
        pendingCookingDeepLink = false
        return p
    }
}

/// Toggle pause/resume on the active cooking timer. Runs in the background — does
/// not foreground the app. Always works because we directly read + update the
/// Activity from the intent itself (no dependency on the app process being alive).
/// Best-effort syncs the in-app TimerService via the coordinator if registered.
struct ToggleCookingTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause"
    static var description = IntentDescription("Pause or resume the cooking timer.")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        print("[CokkeryIntent] ToggleCookingTimerIntent.perform()")
        // Single source of truth: the activity. Toggle its state based on its
        // OWN current state (not the app's TimerService — that's the bug we just
        // fixed; the two could disagree and the toggle would compound the drift).
        for activity in Activity<CookingTimerAttributes>.activities where !activity.content.state.isFinished {
            var state = activity.content.state
            if let frozen = state.pausedRemaining {
                state.endDate = Date().addingTimeInterval(frozen)
                state.pausedRemaining = nil
            } else {
                let remaining = max(0, state.endDate.timeIntervalSinceNow)
                state.pausedRemaining = remaining
            }
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
        // Activity is now in its new state. Tell the in-app view model to read it
        // and snap TimerService to match. No-op if the app is cold (handler nil);
        // CookingModeView's .onAppear path will reconcile on next open.
        await CookingActivityCoordinator.shared.notifyActivityStateChanged()
        return .result()
    }
}

/// Open the app and bring up the doneness check sheet for the current step.
/// Foregrounds the app if it was backgrounded; cold-launches it if killed.
struct OpenDonenessCheckIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Check in"
    static var description = IntentDescription("Open Cookery to check on your dish.")
    static var openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult {
        print("[CokkeryIntent] OpenDonenessCheckIntent.perform()")
        await CookingActivityCoordinator.shared.requestDonenessCheck()
        return .result()
    }
}
