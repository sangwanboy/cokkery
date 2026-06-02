import Foundation
import Observation

@MainActor
@Observable
final class ChatViewModel {
    struct Message: Identifiable, Hashable {
        let id: UUID
        let role: ChatRole
        var content: String
        let timestamp: Date
        /// Photo the user attached to this turn (JPEG bytes). Rendered as a thumbnail
        /// inside the chat bubble and sent to Gemini with the prompt.
        var imageJPEG: Data?

        init(id: UUID = UUID(), role: ChatRole, content: String, timestamp: Date = .now, imageJPEG: Data? = nil) {
            self.id = id
            self.role = role
            self.content = content
            self.timestamp = timestamp
            self.imageJPEG = imageJPEG
        }
    }

    var messages: [Message] = []
    var isStreaming: Bool = false
    var error: String? = nil

    private let env: AppEnvironment
    private let recipe: RecipeDTO
    private var currentStep: CookingStepDTO

    init(env: AppEnvironment, recipe: RecipeDTO, currentStep: CookingStepDTO) {
        self.env = env
        self.recipe = recipe
        self.currentStep = currentStep
    }

    func updateCurrentStep(_ step: CookingStepDTO) {
        currentStep = step
    }

    func send(_ text: String, imageJPEG: Data? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Allow image-only sends (no text), but block fully empty + no-image sends.
        guard !isStreaming, !(trimmed.isEmpty && imageJPEG == nil) else { return }
        let user = Message(role: .user, content: trimmed, imageJPEG: imageJPEG)
        messages.append(user)

        let assistant = Message(role: .assistant, content: "")
        messages.append(assistant)
        let assistantID = assistant.id

        let turns = messages.dropLast().map {
            ChatTurn(role: $0.role, content: $0.content, imageJPEG: $0.imageJPEG)
        }

        isStreaming = true
        error = nil

        Task {
            do {
                let stream = env.apiClient.chatStream(
                    messages: Array(turns),
                    recipeName: recipe.name,
                    step: currentStep,
                    totalSteps: recipe.steps.count
                )
                for try await delta in stream {
                    if let idx = messages.firstIndex(where: { $0.id == assistantID }) {
                        messages[idx].content += delta
                    }
                }
            } catch {
                self.error = (error as? ClaudeAPIError)?.errorDescription ?? error.localizedDescription
                if let idx = messages.firstIndex(where: { $0.id == assistantID }) {
                    messages.remove(at: idx)
                }
            }
            isStreaming = false
        }
    }

    func clear() {
        messages.removeAll()
    }
}
