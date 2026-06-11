import Foundation

/// A lightweight, Codable representation of a single chat turn for transcript persistence.
///
/// Stored as part of a JSON-encoded `[StoredChatMessage]` array in
/// `CookingSession.chatTranscriptData`. Image data is intentionally NOT persisted —
/// the blob is for resume-context continuity only, not full-fidelity replay.
/// User-supplied `content` must pass through StringSanitizer before re-injection
/// into any Gemini prompt.
struct StoredChatMessage: Codable {
    let id: UUID
    let roleRaw: String   // "user" or "assistant"
    let content: String
    let timestamp: Date
    // imageJPEG is intentionally NOT stored — too large for a transcript blob.
    // A user photo in the chat is not re-rendered on resume; only text is persisted.
}
