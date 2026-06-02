import Foundation
import SwiftData

@Model
final class CookingStep {
    var id: UUID
    var order: Int
    var instruction: String
    var label: String?
    var timerSeconds: Int
    var requiresPhotoCheck: Bool
    var donenessIndicators: String?

    init(
        id: UUID = UUID(),
        order: Int,
        instruction: String,
        label: String? = nil,
        timerSeconds: Int = 0,
        requiresPhotoCheck: Bool = false,
        donenessIndicators: String? = nil
    ) {
        self.id = id
        self.order = order
        self.instruction = instruction
        self.label = label
        self.timerSeconds = timerSeconds
        self.requiresPhotoCheck = requiresPhotoCheck
        self.donenessIndicators = donenessIndicators
    }
}

struct CookingStepDTO: Codable, Hashable, Identifiable {
    var id: UUID
    var order: Int
    var instruction: String
    var label: String?
    var timerSeconds: Int
    var requiresPhotoCheck: Bool
    var donenessIndicators: String?

    enum CodingKeys: String, CodingKey {
        case id, order, instruction, label, timerSeconds, requiresPhotoCheck, donenessIndicators
    }

    init(
        id: UUID = UUID(),
        order: Int,
        instruction: String,
        label: String? = nil,
        timerSeconds: Int = 0,
        requiresPhotoCheck: Bool = false,
        donenessIndicators: String? = nil
    ) {
        self.id = id
        self.order = order
        self.instruction = instruction
        self.label = label
        self.timerSeconds = timerSeconds
        self.requiresPhotoCheck = requiresPhotoCheck
        self.donenessIndicators = donenessIndicators
    }

    init(from container: KeyedDecodingContainer<CodingKeys>) throws {
        let id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        let order = try container.decode(Int.self, forKey: .order)
        let instruction = try container.decode(String.self, forKey: .instruction)
        let label = try container.decodeIfPresent(String.self, forKey: .label)
        let timer = (try? container.decode(Int.self, forKey: .timerSeconds)) ?? 0
        let requires = (try? container.decode(Bool.self, forKey: .requiresPhotoCheck)) ?? false
        let indicators = try container.decodeIfPresent(String.self, forKey: .donenessIndicators)
        self.init(
            id: id, order: order, instruction: instruction, label: label,
            timerSeconds: timer, requiresPhotoCheck: requires, donenessIndicators: indicators
        )
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(from: container)
    }

    init(from model: CookingStep) {
        self.id = model.id
        self.order = model.order
        self.instruction = model.instruction
        self.label = model.label
        self.timerSeconds = model.timerSeconds
        self.requiresPhotoCheck = model.requiresPhotoCheck
        self.donenessIndicators = model.donenessIndicators
    }
}

extension CookingStep {
    convenience init(dto: CookingStepDTO) {
        self.init(
            id: dto.id,
            order: dto.order,
            instruction: dto.instruction,
            label: dto.label,
            timerSeconds: dto.timerSeconds,
            requiresPhotoCheck: dto.requiresPhotoCheck,
            donenessIndicators: dto.donenessIndicators
        )
    }
}
