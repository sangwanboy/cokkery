import Testing
import Foundation
@testable import coockery_app

/// Tests for the on-device Foundation Models augmentation layer.
///
/// These run in the simulator / CI where the on-device model is NOT available, so they
/// assert the **graceful-fallback contract**: every method must return nil (never crash,
/// never block) when `isAvailable` is false. The model-present path is exercised manually
/// on a Foundation-Models-capable device.
struct OnDeviceTextServiceTests {

    @Test("glanceLabel falls back to nil when the on-device model is unavailable")
    func glanceLabelFallsBack() async {
        let svc = OnDeviceTextService.shared
        // In the test environment the model is unavailable; the method must yield nil so
        // callers keep their existing (possibly nil) recipe label — i.e. zero regression.
        if !svc.isAvailable {
            let label = await svc.glanceLabel(for: "Sear the chicken skin-side down for 6 minutes")
            #expect(label == nil)
        }
    }

    @Test("categorize falls back to nil when the on-device model is unavailable")
    func categorizeFallsBack() async {
        let svc = OnDeviceTextService.shared
        if !svc.isAvailable {
            let groups = await svc.categorize(ingredients: ["onion", "milk", "chicken"])
            #expect(groups == nil)
        }
    }

    @Test("empty / whitespace input returns nil without touching the model")
    func emptyInputIsNil() async {
        let svc = OnDeviceTextService.shared
        #expect(await svc.glanceLabel(for: "   ") == nil)
        #expect(await svc.categorize(ingredients: ["", "  "]) == nil)
    }

    @Test("parseCategories sorts known ingredients and drops hallucinated extras")
    func parseCategoriesParsesAndGuards() {
        let raw = """
        Produce: onion
        Dairy: milk
        Protein: chicken
        Produce: dragonfruit
        garbage line with no colon
        Spices: salt
        """
        let groups = OnDeviceTextService.parseCategories(
            raw,
            knownNames: ["onion", "milk", "chicken", "salt"]
        )
        #expect(groups["Produce"] == ["onion"])      // dragonfruit was not in knownNames → dropped
        #expect(groups["Dairy"] == ["milk"])
        #expect(groups["Protein"] == ["chicken"])
        #expect(groups["Spices"] == ["salt"])
        // Hallucinated ingredient never appears anywhere.
        let allValues = groups.values.flatMap { $0 }
        #expect(!allValues.contains("dragonfruit"))
    }

    @Test("parseCategories maps unknown section names to Other")
    func parseCategoriesUnknownSection() {
        let raw = "Frozen: peas"
        let groups = OnDeviceTextService.parseCategories(raw, knownNames: ["peas"])
        #expect(groups["Other"] == ["peas"])
    }
}
