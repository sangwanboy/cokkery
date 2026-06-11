import Foundation
import ActivityKit

/// Owns the lifecycle of the cooking-timer Live Activity. The TimerService calls start/update/end
/// here; the Widget Extension (separate target) reads `CookingTimerAttributes.ContentState` and
/// renders the Lock Screen, Dynamic Island, and Always-On views.
///
/// If the Widget Extension target isn't installed yet, `Activity.request(...)` will simply throw
/// and we log it — the app continues to work, just without the on-Lock-Screen UI.
@MainActor
final class LiveActivityService {
    static let shared = LiveActivityService()
    private init() {}

    private var current: Activity<CookingTimerAttributes>?

    var isAvailable: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// Start a new Live Activity for a cooking-timer run.
    ///
    /// **Tear down EVERY orphan first**, not just our tracked `current`. Activities survive
    /// the app process — if the user killed the app mid-cooking (or our `current` reference
    /// was lost across a relaunch), the OS still keeps the previous Activity alive on the
    /// Lock Screen until its `staleDate` passes. The first user report of "3-4 tiers on my
    /// lock screen" was exactly this: a new activity getting created on top of orphans from
    /// prior sessions.
    ///
    /// **Sequencing matters.** All ends are awaited inside the same Task as the new request
    /// so the OS never has two of our activities at once.
    func start(recipeName: String, stepLabel: String?, endDate: Date, totalSeconds: Int, requiresPhotoCheck: Bool = false) {
        guard isAvailable else { return }
        current = nil
        let attributes = CookingTimerAttributes(recipeName: recipeName, totalSeconds: totalSeconds)
        let state = CookingTimerAttributes.ContentState(
            endDate: endDate,
            isFinished: false,
            stepLabel: stepLabel,
            requiresPhotoCheck: requiresPhotoCheck
        )
        Task { @MainActor in
            for activity in Activity<CookingTimerAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            do {
                // staleDate = endDate so the widget gets `context.isStale == true` the
                // instant the timer should finish — even if the app is backgrounded /
                // killed and TimerService.tick() never fires to push the .finished state.
                // The widget reads `isStale || isFinished` to render the Done UI.
                let content = ActivityContent(state: state, staleDate: endDate)
                current = try Activity.request(
                    attributes: attributes,
                    content: content,
                    pushType: nil
                )
            } catch {
                // Most common cause when this throws: Widget Extension target isn't installed yet.
                print("LiveActivity start failed: \(error.localizedDescription)")
            }
        }
    }

    /// Clean up any orphaned activities from prior app sessions. Called once on app launch
    /// before any cooking flow can start a new activity. Without this, if the app was killed
    /// while a Live Activity was running, the activity stays visible on the Lock Screen and
    /// the next cooking session stacks a second card on top.
    func dismissOrphanActivities() {
        Task { @MainActor in
            for activity in Activity<CookingTimerAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            current = nil
        }
    }

    /// Push a new `endDate` (e.g. when the user taps +1 min) without ending the activity.
    func update(endDate: Date, stepLabel: String?) {
        guard let activity = current else { return }
        let state = CookingTimerAttributes.ContentState(
            endDate: endDate,
            isFinished: false,
            stepLabel: stepLabel
        )
        Task {
            await activity.update(ActivityContent(state: state, staleDate: endDate))
        }
    }

    /// Pause the activity in place — freezes the countdown at `remaining` seconds, sets
    /// `pausedRemaining` so the widget renders the static M:SS + Resume button. Used by
    /// the in-app TimerService.pause() so the in-app and DI button take the same path.
    func pause(remaining: TimeInterval, stepLabel: String?) {
        guard let activity = current else { return }
        let currentEnd = activity.content.state.endDate
        var state = activity.content.state
        state.pausedRemaining = remaining
        state.stepLabel = stepLabel
        Task {
            // staleDate stays as the original endDate — while paused the activity
            // shouldn't go stale on the wall clock, but we keep a value to satisfy the
            // API. The widget reads `pausedRemaining` first.
            await activity.update(ActivityContent(state: state, staleDate: currentEnd.addingTimeInterval(60 * 60)))
        }
    }

    /// Resume the activity — pushes a fresh `endDate` `remaining` seconds out, clears
    /// `pausedRemaining` so the widget switches back to live countdown + Pause button.
    func resume(remaining: TimeInterval, stepLabel: String?) {
        guard let activity = current else { return }
        let endDate = Date().addingTimeInterval(remaining)
        var state = activity.content.state
        state.endDate = endDate
        state.pausedRemaining = nil
        state.stepLabel = stepLabel
        Task {
            await activity.update(ActivityContent(state: state, staleDate: endDate))
        }
    }

    /// Mark the activity as finished. It stays on the Lock Screen briefly so the user sees the
    /// "Time's up" state, then dismisses automatically.
    func finish(stepLabel: String?) {
        guard let activity = current else { return }
        let state = CookingTimerAttributes.ContentState(
            endDate: .now,
            isFinished: true,
            stepLabel: stepLabel
        )
        Task {
            await activity.end(
                ActivityContent(state: state, staleDate: nil),
                dismissalPolicy: .after(.now + 10)
            )
            current = nil
        }
    }

    /// Cancel and tear down ALL of our activities immediately (used on stop/reset).
    /// Sweeps `Activity<CookingTimerAttributes>.activities` rather than just our
    /// tracked `current` so orphans from prior app sessions get cleaned up too.
    func endImmediately() {
        current = nil
        Task { @MainActor in
            for activity in Activity<CookingTimerAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
