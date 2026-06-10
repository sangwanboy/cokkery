import Testing
import Foundation
@testable import coockery_app

// MARK: - VoiceControlServiceTests
//
// All tests operate on text transcripts only. No audio files, no microphone,
// no AVAudioSession. Tests call VoiceControlService.matchCommand(_:) (static,
// synchronous) and VoiceControlService.confidenceTier(_:) directly.
//
// State-machine tests that mutate VoiceControlService.shared must reset state
// in teardown to avoid cross-test pollution. The @Suite(.serialized) ensures
// no two tests run concurrently against the shared singleton.

@Suite(.serialized)
@MainActor
struct VoiceControlServiceTests {

    // MARK: - Command matching tests

    @Test func matchesNextStep() {
        #expect(VoiceControlService.matchCommand("next step") == .next)
        #expect(VoiceControlService.matchCommand("Next Step") == .next)
        #expect(VoiceControlService.matchCommand("next") == .next)
    }

    @Test func matchesBack() {
        #expect(VoiceControlService.matchCommand("previous step") == .back)
        #expect(VoiceControlService.matchCommand("go back") == .back)
        #expect(VoiceControlService.matchCommand("back") == .back)
        #expect(VoiceControlService.matchCommand("previous") == .back)
    }

    @Test func matchesDone() {
        #expect(VoiceControlService.matchCommand("done") == .done)
        #expect(VoiceControlService.matchCommand("done with this step") == .done)
    }

    @Test func matchesStartTimer() {
        #expect(VoiceControlService.matchCommand("start timer") == .startTimer)
        #expect(VoiceControlService.matchCommand("start the timer") == .startTimer)
    }

    @Test func matchesStopTimer() {
        #expect(VoiceControlService.matchCommand("stop timer") == .stopTimer)
        #expect(VoiceControlService.matchCommand("pause timer") == .stopTimer)
        #expect(VoiceControlService.matchCommand("stop the timer") == .stopTimer)
    }

    @Test func matchesReadStep() {
        #expect(VoiceControlService.matchCommand("repeat") == .readStep)
        #expect(VoiceControlService.matchCommand("read step") == .readStep)
        // "read the instruction" contains " read " so it matches via word-boundary check
        #expect(VoiceControlService.matchCommand("read the instruction") == .readStep)
    }

    @Test func noMatchForUnrelatedUtterance() {
        #expect(VoiceControlService.matchCommand("how much olive oil") == nil)
        #expect(VoiceControlService.matchCommand("is this done") == nil)
        #expect(VoiceControlService.matchCommand("") == nil)
        #expect(VoiceControlService.matchCommand("   ") == nil)
    }

    @Test func noMatchForPartialKeyword() {
        // "baking" contains no command keyword
        #expect(VoiceControlService.matchCommand("baking") == nil)
        // "readiness" should NOT match "read" — word-boundary fix applied in implementation
        // (text == "read" || text.hasPrefix("read ") || text.contains(" read "))
        // "readiness" satisfies none of these → nil
        #expect(VoiceControlService.matchCommand("readiness") == nil)
    }

    // MARK: - Confidence tier tests

    @Test func lowConfidenceIsIgnored() {
        #expect(VoiceControlService.confidenceTier(0.55) == .low)
        #expect(VoiceControlService.confidenceTier(0.0) == .low)
        #expect(VoiceControlService.confidenceTier(0.599) == .low)
    }

    @Test func mediumConfidenceRequiresConfirmation() {
        #expect(VoiceControlService.confidenceTier(0.6) == .medium)
        #expect(VoiceControlService.confidenceTier(0.75) == .medium)
        #expect(VoiceControlService.confidenceTier(0.85) == .medium)
    }

    @Test func highConfidenceExecutesImmediately() {
        #expect(VoiceControlService.confidenceTier(0.86) == .high)
        #expect(VoiceControlService.confidenceTier(1.0) == .high)
    }

    // MARK: - State machine tests (no audio)

    @Test func initialStateIsIdle() {
        // The shared singleton starts idle (no listening has been requested).
        // stopListening() resets to .idle — call it first to neutralize any prior test state.
        VoiceControlService.shared.stopListening()
        #expect(VoiceControlService.shared.state == .idle)
    }

    @Test func isEnabledDefaultsFalse() {
        // A fresh install has voice control off. Reset UserDefaults to simulate that.
        UserDefaults.standard.removeObject(forKey: "voiceControl.enabled")
        #expect(VoiceControlService.shared.isEnabled == false)
    }

    @Test func confirmPendingCommandCallsHandler() {
        var capturedCommand: VoiceControlService.Command? = nil
        VoiceControlService.shared.onCommand = { cmd in capturedCommand = cmd }
        // Inject a pending command directly (bypasses audio/recognition).
        VoiceControlService.shared.pendingConfirmation = VoiceControlService.PendingCommand(
            command: .next, transcript: "next step", confidence: 0.7
        )
        VoiceControlService.shared.confirmPendingCommand()
        #expect(capturedCommand == .next)
        #expect(VoiceControlService.shared.pendingConfirmation == nil)
        // Teardown
        VoiceControlService.shared.onCommand = nil
    }

    @Test func dismissPendingCommandClearsWithoutFiring() {
        var capturedCommand: VoiceControlService.Command? = nil
        VoiceControlService.shared.onCommand = { cmd in capturedCommand = cmd }
        VoiceControlService.shared.pendingConfirmation = VoiceControlService.PendingCommand(
            command: .back, transcript: "go back", confidence: 0.72
        )
        VoiceControlService.shared.dismissPendingCommand()
        #expect(VoiceControlService.shared.pendingConfirmation == nil)
        #expect(capturedCommand == nil)  // handler was NOT called
        // Teardown
        VoiceControlService.shared.onCommand = nil
    }
}
