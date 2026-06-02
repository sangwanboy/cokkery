import Foundation
import SwiftData

enum ChatRole: String, Codable {
    case user, assistant
}

@Model
final class ChatMessage {
    var id: UUID
    var roleRaw: String
    var content: String
    var timestamp: Date
    var attachedImageData: Data?

    var role: ChatRole {
        get { ChatRole(rawValue: roleRaw) ?? .user }
        set { roleRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        role: ChatRole,
        content: String,
        timestamp: Date = .now,
        attachedImageData: Data? = nil
    ) {
        self.id = id
        self.roleRaw = role.rawValue
        self.content = content
        self.timestamp = timestamp
        self.attachedImageData = attachedImageData
    }
}
