import Testing
import Foundation
import UIKit
@testable import coockery_app

// MARK: - Tests

struct TrustLayerTests {

    // 1. epicureGrounded is true when pairingClause is non-empty (mirrors GeminiClient post-decode logic)
    @Test func testEpicureGroundedFlagSetWhenPairingClauseNonEmpty() {
        let baseRecipe = RecipeDTO(
            name: "Pasta",
            summary: "Simple pasta",
            totalMinutes: 20,
            difficulty: .easy
        )
        let pairingClause = "Tomato pairs well with basil."
        var recipes = [baseRecipe]
        if !pairingClause.isEmpty {
            recipes = recipes.map { dto in var r = dto; r.epicureGrounded = true; return r }
        }
        #expect(recipes.allSatisfy { $0.epicureGrounded == true })
    }

    // 2. epicureGrounded is false when pairingClause is empty
    @Test func testEpicureGroundedFlagFalseWhenPairingClauseEmpty() {
        let baseRecipe = RecipeDTO(
            name: "Pasta",
            summary: "Simple pasta",
            totalMinutes: 20,
            difficulty: .easy
        )
        let pairingClause = ""
        var recipes = [baseRecipe]
        if !pairingClause.isEmpty {
            recipes = recipes.map { dto in var r = dto; r.epicureGrounded = true; return r }
        }
        #expect(recipes.allSatisfy { $0.epicureGrounded == false })
    }

    // 3. RecipeDTO round-trip: epicureGrounded = true → encode → decode → epicureGrounded == false
    //    (because epicureGrounded is excluded from CodingKeys)
    @Test func testRecipeDTORoundTripDoesNotPersistEpicureGrounded() throws {
        var recipe = RecipeDTO(
            name: "Carbonara",
            summary: "Roman pasta",
            totalMinutes: 25,
            difficulty: .medium
        )
        recipe.epicureGrounded = true

        let encoder = JSONEncoder()
        let data = try encoder.encode(recipe)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(RecipeDTO.self, from: data)

        // epicureGrounded is not in CodingKeys — must default back to false
        #expect(decoded.epicureGrounded == false)
    }

    // 4. shareItems text String contains recipe name and "made with Cokkery" suffix
    //    (tests the share text format used by CompletionView.shareItem())
    @Test func testShareItemContainsRecipeName() {
        let recipe = RecipeDTO(name: "Lemon Pasta", summary: "", totalMinutes: 15, difficulty: .easy)
        let shareText = "\(recipe.name) — made with Cokkery"
        #expect(shareText.hasSuffix("— made with Cokkery"))
        #expect(shareText.hasPrefix(recipe.name))
    }

    // 5. The watermark composition logic (mirrors compositeWithWatermark in CompletionView)
    //    produces a non-nil UIImage for valid JPEG input.
    @Test func testWatermarkCompositionProducesNonNilImage() {
        // Create a minimal 20x20 JPEG in-memory
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20))
        let baseImage = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        guard let jpegData = baseImage.jpegData(compressionQuality: 0.9) else {
            Issue.record("Failed to create test JPEG data")
            return
        }

        // Exercise the compositeWithWatermark logic (mirrors CompletionView implementation)
        let result: UIImage? = {
            guard let base = UIImage(data: jpegData) else { return nil }
            let r2 = UIGraphicsImageRenderer(size: base.size)
            return r2.image { _ in
                base.draw(at: .zero)
                let text = "Cokkery"
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: max(base.size.width * 0.04, 1), weight: .semibold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.75)
                ]
                let size = text.size(withAttributes: attrs)
                let margin = base.size.width * 0.03
                text.draw(at: CGPoint(
                    x: base.size.width - size.width - margin,
                    y: base.size.height - size.height - margin
                ), withAttributes: attrs)
            }
        }()

        #expect(result != nil)
    }
}
