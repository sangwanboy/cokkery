import Foundation
import Observation
import SwiftData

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

    // MARK: - Chat persistence (H4)

    /// Maximum number of messages stored in the transcript blob (caps blob size).
    private let maxStoredMessages = 50

    /// Session ID used to locate the CookingSession for transcript write-back.
    /// Set via `configure(sessionID:modelContext:)` after the session is created.
    private var sessionID: UUID?

    /// SwiftData context for reading/writing the transcript blob.
    /// Set via `configure(sessionID:modelContext:)` after the session is created.
    private var modelContext: ModelContext?

    init(env: AppEnvironment, recipe: RecipeDTO, currentStep: CookingStepDTO) {
        self.env = env
        self.recipe = recipe
        self.currentStep = currentStep
    }

    /// Inject the session identity needed for transcript persistence.
    /// Call from CookingModeView after `persistOrResumeSession()` has established the session.
    func configure(sessionID: UUID, modelContext: ModelContext) {
        self.sessionID = sessionID
        self.modelContext = modelContext
    }

    /// Load the saved transcript from the session blob on resume.
    /// Call from CookingModeView `.onAppear` after `configure(sessionID:modelContext:)`.
    func loadTranscript() {
        guard let sessionID, let modelContext else { return }
        let descriptor = FetchDescriptor<CookingSession>(
            predicate: #Predicate { $0.id == sessionID }
        )
        guard let session = try? modelContext.fetch(descriptor).first,
              let data = session.chatTranscriptData,
              let stored = try? JSONDecoder().decode([StoredChatMessage].self, from: data)
        else { return }
        messages = stored.map { s in
            Message(id: s.id, role: ChatRole(rawValue: s.roleRaw) ?? .user,
                    content: s.content, timestamp: s.timestamp)
        }
    }

    /// Persist the current transcript to the session blob.
    /// Called at the end of the streaming loop in `send(_:imageJPEG:)`.
    private func persistTranscript() {
        guard let sessionID, let modelContext else { return }
        let capped = messages.suffix(maxStoredMessages)
        let stored = capped.map { m in
            StoredChatMessage(id: m.id, roleRaw: m.role.rawValue,
                              content: m.content, timestamp: m.timestamp)
        }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        let descriptor = FetchDescriptor<CookingSession>(
            predicate: #Predicate { $0.id == sessionID }
        )
        guard let session = try? modelContext.fetch(descriptor).first else { return }
        session.chatTranscriptData = data
        save(modelContext)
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
                self.error = (error as? AIClientError)?.errorDescription ?? error.localizedDescription
                if let idx = messages.firstIndex(where: { $0.id == assistantID }) {
                    messages.remove(at: idx)
                }
            }
            isStreaming = false
            persistTranscript()
        }
    }

    func clear() {
        messages.removeAll()
    }
}
