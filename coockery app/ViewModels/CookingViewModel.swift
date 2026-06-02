import ActivityKit
import Foundation
import SwiftUI
import Observation

@MainActor
@Observable
final class CookingViewModel {
    let recipe: RecipeDTO
    private(set) var currentStepIndex: Int = 0
    var isComplete: Bool = false
    var stepCompletedTrigger: Int = 0
    var timerFinishedTrigger: Int = 0
    var showDonenessCheck: Bool = false
    var showCompletion: Bool = false

    let timer = TimerService()
    private(set) var chat: ChatViewModel

    let env: AppEnvironment

    var currentStep: CookingStepDTO {
        guard recipe.steps.indices.contains(currentStepIndex) else {
            return recipe.steps.last ?? CookingStepDTO(order: 0, instruction: "")
        }
        return recipe.steps.sorted(by: { $0.order < $1.order })[currentStepIndex]
    }

    var sortedSteps: [CookingStepDTO] { recipe.steps.sorted(by: { $0.order < $1.order }) }

    /// On-device-generated short labels for the Live Activity glance, keyed by step `order`.
    /// Populated lazily by `precomputeGlanceLabels()` when Apple's Foundation Models model is
    /// available; empty otherwise. Read via `activityLabel(for:)`.
    private var glanceLabels: [Int: String] = [:]

    /// The label to show on the Live Activity for a step: the recipe's own short label if it
    /// has one, else the on-device summary, else nil (no label — exactly today's behavior).
    private func activityLabel(for step: CookingStepDTO) -> String? {
        if let label = step.label, !label.isEmpty { return label }
        return glanceLabels[step.order]
    }

    init(recipe: RecipeDTO, env: AppEnvironment) {
        self.recipe = recipe
        self.env = env
        self.chat = ChatViewModel(env: env, recipe: recipe, currentStep: recipe.steps.first ?? CookingStepDTO(order: 0, instruction: ""))
        bindTimerFinish()
        registerLiveActivityHandlers()
        autostartTimerIfNeeded()
        precomputeGlanceLabels()
    }

    /// Generate ultra-short Live Activity labels on-device for any step lacking its own
    /// `label`. Fully private + offline; no-op when the model is unavailable. Runs detached
    /// from init so it never blocks the cooking UI.
    private func precomputeGlanceLabels() {
        guard OnDeviceTextService.shared.isAvailable else { return }
        let steps = sortedSteps.filter { ($0.label ?? "").isEmpty }
        guard !steps.isEmpty else { return }
        Task { [weak self] in
            for step in steps {
                guard let label = await OnDeviceTextService.shared.glanceLabel(for: step.instruction) else { continue }
                self?.glanceLabels[step.order] = label
            }
        }
    }

    /// Hook the Live Activity intent buttons to this view model. The intent updates
    /// the Activity FIRST, then fires `onActivityStateChanged` so we can read the new
    /// state and reconcile in-app. (Previously the handler called `pauseOrResumeTimer()`
    /// which toggled based on the app's `timer.state` — but the intent toggled based on
    /// the activity's state. If they drifted apart, every tap compounded the drift.
    /// The activity is now the single source of truth.)
    func registerLiveActivityHandlers() {
        CookingActivityCoordinator.shared.onActivityStateChanged = { [weak self] in
            self?.reconcileWithLiveActivity()
        }
        CookingActivityCoordinator.shared.onRequestDonenessCheck = { [weak self] in
            self?.presentDonenessCheck()
        }
    }

    func unregisterLiveActivityHandlers() {
        CookingActivityCoordinator.shared.onActivityStateChanged = nil
        CookingActivityCoordinator.shared.onRequestDonenessCheck = nil
    }

    /// Called from CookingModeView.onAppear and on scene-foreground:
    /// 1. Consume any pending doneness check the cold-launch intent queued.
    /// 2. **Reconcile in-app TimerService with the live Activity state.** If the user
    ///    paused (or resumed) from the Lock Screen / Dynamic Island while the app
    ///    was cold or backgrounded, the coordinator handler didn't fire — the
    ///    activity itself was updated via `Activity.update(...)` but TimerService
    ///    kept running. On foreground we read `Activity<CookingTimerAttributes>.activities`
    ///    and snap our timer to match. This is the only thing keeping DI / Lock Screen
    ///    state from drifting out of sync with the in-app timer.
    func consumePendingLiveActivityRequests() {
        if CookingActivityCoordinator.shared.consumePendingDonenessCheck() {
            presentDonenessCheck()
        }
        reconcileWithLiveActivity()
    }

    /// Snap the in-app `TimerService` to match the active Live Activity's state.
    /// Called on foreground so the in-app timer doesn't keep ticking past a Lock-Screen
    /// pause (which used to be the visible bug: DI/Lock-Screen card showed a frozen
    /// `pausedRemaining` while the in-app timer ring kept counting down).
    private func reconcileWithLiveActivity() {
        guard let activity = Activity<CookingTimerAttributes>.activities.first else { return }
        let state = activity.content.state
        // Paused on the activity but running in-app → snap in-app to paused.
        if state.pausedRemaining != nil && timer.state == .running {
            timer.pause()
            return
        }
        // Running on the activity but paused in-app → resume in-app from where it left off.
        if state.pausedRemaining == nil && timer.state == .paused {
            timer.resume()
            return
        }
        // Activity finished/stale but we're still running → stop the in-app timer.
        if state.isFinished && timer.state == .running {
            timer.stop()
        }
    }

    private func bindTimerFinish() {
        timer.onFinish = { [weak self] in
            guard let self = self else { return }
            self.timerFinishedTrigger &+= 1
            if self.currentStep.requiresPhotoCheck {
                self.showDonenessCheck = true
            }
        }
    }

    func advanceStep() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        stepCompletedTrigger &+= 1
        timer.stop()
        let next = currentStepIndex + 1
        if next >= sortedSteps.count {
            isComplete = true
            showCompletion = true
            return
        }
        currentStepIndex = next
        chat.updateCurrentStep(currentStep)
        autostartTimerIfNeeded()
    }

    func presentDonenessCheck() {
        showDonenessCheck = true
    }

    func dismissDonenessCheck() {
        showDonenessCheck = false
    }

    func handleDoneness(_ result: DonenessResult) {
        switch result {
        case .done:
            advanceStep()
        case .needsMoreTime(let seconds, _):
            timer.extendBy(seconds: seconds)
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .overcooked:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .uncertain:
            break
        }
        showDonenessCheck = false
    }

    func skipDonenessCheck() {
        // Critical: dismiss the modal sheet AND advance. Without the dismiss, the
        // doneness sheet stays on top of the next step's cooking view — the user taps
        // Skip and nothing visibly changes (sheet stays up).
        showDonenessCheck = false
        advanceStep()
    }

    func pauseOrResumeTimer() {
        switch timer.state {
        case .running: timer.pause()
        case .paused:  timer.resume()
        case .idle:    timer.start(seconds: currentStep.timerSeconds, recipeName: recipe.name, stepLabel: activityLabel(for: currentStep))
        case .finished: break
        }
    }

    func extendOneMinute() {
        timer.extendBy(seconds: 60)
    }

    func resetTimer() {
        if currentStep.timerSeconds > 0 {
            timer.start(seconds: currentStep.timerSeconds, recipeName: recipe.name, stepLabel: activityLabel(for: currentStep))
        }
    }

    private func autostartTimerIfNeeded() {
        if currentStep.timerSeconds > 0 {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            timer.start(seconds: currentStep.timerSeconds, recipeName: recipe.name, stepLabel: activityLabel(for: currentStep))
        } else {
            timer.stop()
        }
    }
}
