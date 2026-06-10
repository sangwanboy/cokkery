import Testing
import XCTest
import Foundation
@testable import coockery_app

// MARK: - ChatViewModelTests
//
// These tests exercise ChatViewModel with the real GeminiClient (no mocks).
// Tests that require a live Gemini call are guarded by XCTSkipUnless(quickNetworkAvailable())
// so they skip gracefully in CI / offline / no-credential environments.
//
// Structural assertions (non-empty reply, role ordering) are used rather than
// exact-string matching because model output is non-deterministic.

@MainActor
struct ChatViewModelTests {

    private func makeVM() -> ChatViewModel {
        let env = makeRealEnv()
        let step = MockRecipes.lemonGarlicPasta.steps[2]
        return ChatViewModel(env: env, recipe: MockRecipes.lemonGarlicPasta, currentStep: step)
    }

    // MARK: - Structural / non-network tests

    @Test func emptyMessageIsIgnored() {
        let vm = makeVM()
        vm.send("")
        vm.send("   \n\t   ")
        #expect(vm.messages.isEmpty)
    }

    @Test func clearRemovesAllMessages() async throws {
        let vm = makeVM()
        // Inject a user turn directly via send() — no network call needed to verify clear().
        vm.send("Help!")
        // Give the stream task a moment to enqueue the assistant slot.
        try await Task.sleep(for: .milliseconds(100))
        #expect(!vm.messages.isEmpty)
        vm.clear()
        #expect(vm.messages.isEmpty)
    }

    @Test func sendPreservesUserAssistantOrdering() async throws {
        let hasNetwork = quickNetworkAvailable()
        try XCTSkipUnless(hasNetwork, "Skipped: no Vertex credentials or no network")
        let vm = makeVM()
        vm.send("Why this step?")
        // Wait up to 15 s for the assistant message to stream in.
        let deadline = Date.now.addingTimeInterval(15)
        while vm.messages.count < 2 && Date.now < deadline {
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(vm.messages.count >= 2)
        #expect(vm.messages[0].role == .user)
        #expect(vm.messages[1].role == .assistant)
    }

    @Test func sendAppendsStreamedContentToAssistantMessage() async throws {
        let hasNetwork = quickNetworkAvailable()
        try XCTSkipUnless(hasNetwork, "Skipped: no Vertex credentials or no network")
        let vm = makeVM()
        vm.send("What should I look for here?")
        // Stream up to 20 s.
        let deadline = Date.now.addingTimeInterval(20)
        while (vm.messages.last?.content.isEmpty ?? true) && Date.now < deadline {
            try await Task.sleep(for: .milliseconds(300))
        }
        let assistant = vm.messages.last
        // Structural assertions — the reply must be non-empty; exact wording is model-determined.
        #expect(assistant?.role == .assistant)
        #expect(!(assistant?.content.isEmpty ?? true),
                "Expected a non-empty streamed reply from the real Gemini API")
    }

    @Test func updateCurrentStepDoesNotAffectExistingMessages() {
        let vm = makeVM()
        vm.send("Hi")
        let initialCount = vm.messages.count
        let newStep = MockRecipes.lemonGarlicPasta.steps[5]
        vm.updateCurrentStep(newStep)
        #expect(vm.messages.count == initialCount)
    }
}
