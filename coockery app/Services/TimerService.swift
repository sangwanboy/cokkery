import Foundation
import Observation

@MainActor
@Observable
final class TimerService {
    enum State: Equatable {
        case idle, running, paused, finished
    }

    private(set) var state: State = .idle
    private(set) var totalSeconds: Int = 0
    private(set) var remaining: TimeInterval = 0
    private(set) var fireDate: Date? = nil

    var onFinish: (() -> Void)?

    private var displayTimer: Timer?
    private var pauseSnapshotRemaining: TimeInterval = 0
    private let notificationID = "cokkery.timer.active"
    private var hasNotifiedFinish = false

    // Live Activity context — set by the caller (CookingViewModel) so the Lock Screen widget
    // can show the recipe and current step. Optional: when nil, no Live Activity is requested.
    private var activityRecipeName: String?
    private var activityStepLabel: String?
    private var activityRequiresPhotoCheck: Bool = false

    var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        let elapsed = Double(totalSeconds) - remaining
        return max(0, min(1, elapsed / Double(totalSeconds)))
    }

    func start(seconds: Int, recipeName: String? = nil, stepLabel: String? = nil, requiresPhotoCheck: Bool = false) {
        invalidateDisplayTimer()
        totalSeconds = max(0, seconds)
        remaining = TimeInterval(totalSeconds)
        let fire = Date().addingTimeInterval(remaining)
        fireDate = fire
        state = .running
        hasNotifiedFinish = false
        if let name = recipeName { activityRecipeName = name }
        if let label = stepLabel { activityStepLabel = label }
        activityRequiresPhotoCheck = requiresPhotoCheck
        scheduleNotification()
        startDisplayTimer()
        if let name = activityRecipeName {
            LiveActivityService.shared.start(
                recipeName: name,
                stepLabel: activityStepLabel,
                endDate: fire,
                totalSeconds: totalSeconds,
                requiresPhotoCheck: activityRequiresPhotoCheck
            )
        }
    }

    func pause() {
        guard state == .running else { return }
        pauseSnapshotRemaining = remaining
        state = .paused
        invalidateDisplayTimer()
        fireDate = nil
        Task { @MainActor in
            NotificationService.shared.cancel(identifier: notificationID)
        }
        // Pause the activity in place (do NOT end it) so the widget keeps showing the
        // recipe name + step label and just freezes the countdown into the Resume state.
        LiveActivityService.shared.pause(remaining: pauseSnapshotRemaining, stepLabel: activityStepLabel)
    }

    func resume() {
        guard state == .paused else { return }
        remaining = pauseSnapshotRemaining
        let fire = Date().addingTimeInterval(remaining)
        fireDate = fire
        state = .running
        scheduleNotification()
        startDisplayTimer()
        // Resume the existing activity rather than tearing it down and creating a new
        // one — same activity ID continues, just with a new endDate, so the DI doesn't
        // flash / re-key.
        LiveActivityService.shared.resume(remaining: remaining, stepLabel: activityStepLabel)
    }

    func reset() {
        invalidateDisplayTimer()
        Task { @MainActor in
            NotificationService.shared.cancel(identifier: notificationID)
        }
        LiveActivityService.shared.endImmediately()
        remaining = TimeInterval(totalSeconds)
        fireDate = nil
        pauseSnapshotRemaining = 0
        state = .idle
        hasNotifiedFinish = false
    }

    func extendBy(seconds: Int) {
        let extra = TimeInterval(seconds)
        switch state {
        case .running:
            remaining += extra
            let fire = Date().addingTimeInterval(remaining)
            fireDate = fire
            totalSeconds = max(totalSeconds, Int(remaining))
            scheduleNotification()
            LiveActivityService.shared.update(endDate: fire, stepLabel: activityStepLabel)
        case .paused:
            pauseSnapshotRemaining += extra
            remaining = pauseSnapshotRemaining
            totalSeconds = max(totalSeconds, Int(remaining))
        case .finished, .idle:
            // Restart from the extra value
            start(seconds: seconds)
        }
        hasNotifiedFinish = false
    }

    func stop() {
        invalidateDisplayTimer()
        Task { @MainActor in
            NotificationService.shared.cancel(identifier: notificationID)
        }
        LiveActivityService.shared.endImmediately()
        state = .idle
        fireDate = nil
    }

    private func startDisplayTimer() {
        invalidateDisplayTimer()
        displayTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        RunLoop.main.add(displayTimer!, forMode: .common)
    }

    private func invalidateDisplayTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }

    private func tick() {
        guard state == .running, let fire = fireDate else { return }
        remaining = max(0, fire.timeIntervalSinceNow)
        if remaining <= 0 {
            state = .finished
            invalidateDisplayTimer()
            if !hasNotifiedFinish {
                hasNotifiedFinish = true
                // Play the user's chosen tone in-app. When the app is backgrounded the
                // scheduled UNNotificationRequest fires its own sound; this is only the
                // foreground audible.
                TimerSoundService.shared.playSelected()
                LiveActivityService.shared.finish(stepLabel: activityStepLabel)
                onFinish?()
            }
        }
    }

    private func scheduleNotification() {
        guard let fire = fireDate else { return }
        let label = activityStepLabel
        Task { @MainActor in
            await NotificationService.shared.scheduleTimerEnd(
                identifier: notificationID,
                fireDate: fire,
                stepLabel: label
            )
        }
    }

}

extension TimerService {
    /// Formats remaining seconds as M:SS for the timer ring display.
    static func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }
}
