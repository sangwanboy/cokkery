import Foundation
import ActivityKit

/// Shared `ActivityAttributes` for the cooking-timer Live Activity.
///
/// Must be a member of BOTH targets: the main app (so it can `Activity.request/update/end`)
/// AND the Widget Extension (so the `ActivityConfiguration` can render it). In Xcode → Inspect
/// this file → "Target Membership" → tick both.
struct CookingTimerAttributes: ActivityAttributes {
    /// Dynamic state — pushed via `Activity.update(_:)` every time the timer changes phase.
    public struct ContentState: Codable, Hashable {
        /// The absolute moment the timer is scheduled to finish. Driving the SwiftUI `Text(timerInterval:)`
        /// view off a `Date` lets the Lock Screen / Dynamic Island animate the countdown locally
        /// without us pushing one update per second.
        public var endDate: Date
        /// `true` once the timer hits zero (or the user pauses/cancels and we move to a final state).
        public var isFinished: Bool
        /// Optional short description of what's cooking right now ("Simmer the sauce").
        public var stepLabel: String?
        /// When the timer is paused, the frozen remaining seconds. `nil` means running. The
        /// widget reads this to decide whether to show a live countdown or a static frozen
        /// time, and whether to render the Pause vs Resume button.
        public var pausedRemaining: TimeInterval?
        /// `true` when the step that started this timer has `requiresPhotoCheck == true`.
        /// Set at `LiveActivityService.start(...)` time and stays constant for the life
        /// of the activity. Drives the finish-state copy in `CookryLiveActivity`.
        public var requiresPhotoCheck: Bool

        public var isPaused: Bool { pausedRemaining != nil }

        public init(endDate: Date, isFinished: Bool = false, stepLabel: String? = nil, pausedRemaining: TimeInterval? = nil, requiresPhotoCheck: Bool = false) {
            self.endDate = endDate
            self.isFinished = isFinished
            self.stepLabel = stepLabel
            self.pausedRemaining = pausedRemaining
            self.requiresPhotoCheck = requiresPhotoCheck
        }

        // Custom decoder so that old activity payloads written before `requiresPhotoCheck`
        // was added (e.g. across an app update mid-session) decode gracefully to `false`
        // rather than throwing on the missing key.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            endDate           = try c.decode(Date.self,         forKey: .endDate)
            isFinished        = try c.decode(Bool.self,         forKey: .isFinished)
            stepLabel         = try c.decodeIfPresent(String.self,       forKey: .stepLabel)
            pausedRemaining   = try c.decodeIfPresent(TimeInterval.self, forKey: .pausedRemaining)
            requiresPhotoCheck = (try? c.decode(Bool.self, forKey: .requiresPhotoCheck)) ?? false
        }
    }

    /// Static for the lifetime of the activity — set once at `Activity.request(...)`.
    public let recipeName: String
    public let totalSeconds: Int

    public init(recipeName: String, totalSeconds: Int) {
        self.recipeName = recipeName
        self.totalSeconds = totalSeconds
    }
}
