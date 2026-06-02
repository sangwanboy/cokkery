import Foundation
import UIKit

final class MockClaudeAPIClient: ClaudeAPIClientProtocol {
    func analyzeIngredients(imageData: Data) async throws -> [IngredientDTO] {
        try await Task.sleep(for: .milliseconds(700))
        return MockRecipes.detectedIngredients
    }

    func suggestRecipes(ingredients: [IngredientDTO]) async throws -> [RecipeDTO] {
        try await Task.sleep(for: .milliseconds(900))
        return MockRecipes.sample
    }

    func suggestRecipesForDish(_ dishName: String) async throws -> [RecipeDTO] {
        try await Task.sleep(for: .milliseconds(900))
        return MockRecipes.sample
    }

    func checkDoneness(imageData: Data, step: CookingStepDTO, recipeName: String) async throws -> DonenessResult {
        try await Task.sleep(for: .milliseconds(1100))
        let verdicts: [DonenessResult] = [
            .done(advice: "That golden crust is exactly what we're after."),
            .needsMoreTime(seconds: 90, advice: "Needs about a minute and a half more — keep an eye on the edges."),
            .done(advice: "Looks perfect. Move to the next step.")
        ]
        return verdicts[Int.random(in: 0..<verdicts.count)]
    }

    func generateDishImage(recipe: RecipeDTO) async throws -> Data {
        try await Task.sleep(for: .milliseconds(1200))
        // Produce a warm terracotta gradient as a stand-in for a real photo.
        let size = CGSize(width: 1024, height: 1024)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            let colors = [UIColor(red: 0.96, green: 0.84, blue: 0.77, alpha: 1).cgColor,
                          UIColor(red: 0.88, green: 0.59, blue: 0.46, alpha: 1).cgColor,
                          UIColor(red: 0.72, green: 0.35, blue: 0.22, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors as CFArray,
                                      locations: [0.0, 0.55, 1.0])!
            cg.drawRadialGradient(gradient,
                                  startCenter: CGPoint(x: size.width * 0.4, y: size.height * 0.35),
                                  startRadius: 20,
                                  endCenter: CGPoint(x: size.width * 0.5, y: size.height * 0.55),
                                  endRadius: size.width * 0.6,
                                  options: [])
        }
        return image.jpegData(compressionQuality: 0.85) ?? Data()
    }

    func chatStream(messages: [ChatTurn], recipeName: String, step: CookingStepDTO, totalSteps: Int) -> AsyncThrowingStream<String, Error> {
        let lastUser = messages.last(where: { $0.role == .user })?.content.lowercased() ?? ""
        let response: String = {
            if lastUser.contains("substitute") {
                return "Yes — swap the parmesan for pecorino or nutritional yeast. The dish stays sharp and savory."
            }
            if lastUser.contains("why") {
                return "We want a deep amber crust before flipping — that's where the flavor lives. If you move it too soon, you lose it."
            }
            if lastUser.contains("help") {
                return "I'm here. Tell me what's worrying you and I'll adjust the next step."
            }
            return "Look for a deep amber crust — about \(max(1, step.timerSeconds / 60)) minutes. Don't peek."
        }()

        return AsyncThrowingStream<String, Error> { continuation in
            Task {
                let words = response.split(separator: " ")
                for (i, word) in words.enumerated() {
                    try? await Task.sleep(for: .milliseconds(60))
                    let chunk = (i == 0 ? "" : " ") + String(word)
                    continuation.yield(chunk)
                }
                continuation.finish()
            }
        }
    }
}
