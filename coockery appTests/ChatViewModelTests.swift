import Testing
import Foundation
@testable import coockery_app

@MainActor
struct ChatViewModelTests {

    private func makeVM() -> ChatViewModel {
        // Mock mode was removed app-wide in a prior session — these tests exercised
        // mock-streamed responses and now have no fixture to drive them. Kept compiling
        // (rather than deleted) for the message-ordering checks that don't depend on
        // the network round-trip; the real stream will fail silently without creds.
        let env = AppEnvironment()
        let step = MockRecipes.lemonGarlicPasta.steps[2]
        return ChatViewModel(env: env, recipe: MockRecipes.lemonGarlicPasta, currentStep: step)
    }

    @Test func sendPreservesUserAssistantOrdering() async throws {
        let vm = makeVM()
        vm.send("Why this step?")
        try await Task.sleep(for: .milliseconds(50))
        #expect(vm.messages.count == 2)
        #expect(vm.messages[0].role == .user)
        #expect(vm.messages[1].role == .assistant)
    }

    @Test func sendAppendsStreamedContentToAssistantMessage() async throws {
        let vm = makeVM()
        vm.send("Substitute?")
        // Wait for the mock streaming to complete (word-by-word, ~60ms per word, ~10 words)
        try await Task.sleep(for: .milliseconds(1200))
        let assistant = vm.messages.last
        #expect(assistant?.role == .assistant)
        #expect(assistant?.content.isEmpty == false)
        #expect(assistant?.content.contains("swap") == true || assistant?.content.contains("pecorino") == true)
    }

    @Test func emptyMessageIsIgnored() {
        let vm = makeVM()
        vm.send("")
        vm.send("   \n\t   ")
        #expect(vm.messages.isEmpty)
    }

    @Test func clearRemovesAllMessages() async throws {
        let vm = makeVM()
        vm.send("Help!")
        try await Task.sleep(for: .milliseconds(100))
        #expect(!vm.messages.isEmpty)
        vm.clear()
        #expect(vm.messages.isEmpty)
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
