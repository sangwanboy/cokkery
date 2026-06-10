import Testing
import Foundation
@testable import coockery_app

/// Golden tests pinning the on-device Epicure pairing values to the figures re-derived
/// from source (so the grounding example can never silently drift from the data).
struct EpicureGroundingTests {

    @Test func serviceLoads() throws {
        let svc = try #require(EpicurePairingService.shared, "epicure.bin / index missing from bundle")
        #expect(svc.n == 1790)
        #expect(svc.d == 300)
        #expect(svc.axisCount == 36)
    }

    @Test func goldenPairScore() throws {
        let svc = try #require(EpicurePairingService.shared)
        let tb = try #require(svc.pairingScore("tomato", "basil"))
        #expect(abs(tb.score - 0.27) < 0.01)          // raw 0.2707
        let tg = try #require(svc.pairingScore("tomato", "garlic"))
        #expect(abs(tg.score - 0.45) < 0.01)          // raw 0.4530
    }

    @Test func goldenCentroid() throws {
        let svc = try #require(EpicurePairingService.shared)
        let (flavors, cuisine) = svc.centroidFlavorAndCuisine(["tomato", "basil", "garlic"])
        let names = flavors.map { $0.axis.replacingOccurrences(of: "cf_", with: "") }
        #expect(names == ["citrus", "woody", "savory"])
        #expect(cuisine?.axis == "Mediterranean")
    }

    @Test func pluralsResolve() throws {
        let svc = try #require(EpicurePairingService.shared)
        #expect(svc.resolve("tomatoes") != nil)        // de-pluralize -> tomato
        #expect(svc.resolve("eggs") != nil)            // -> egg
        #expect(svc.resolve("fresh basil") != nil)     // modifier-strip -> basil
    }

    @Test func groundingTextIsGroundTruth() {
        let s = EpicureGrounding.shared.facts(forIngredients: ["tomato", "basil", "garlic"])
        #expect(s.contains("Mediterranean"))
        #expect(s.contains("strongest pairing"))
        #expect(s.contains("citrus, woody, savory"))
    }

    @Test func groundingEmptyOnSingleIngredient() {
        #expect(EpicureGrounding.shared.facts(forIngredients: ["tomato"]) == "")
    }
}
