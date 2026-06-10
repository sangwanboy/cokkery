import Testing
import Foundation
@testable import coockery_app

/// Pure-function tests for PromptBuilder. No network, no app state.
struct PromptBuilderTests {

    // 1. stepSchemaJSON contains timerSeconds
    @Test func testStepSchemaJSONContainsTimerSeconds() {
        #expect(PromptBuilder.stepSchemaJSON().contains("timerSeconds"))
    }

    // 2. stepSchemaJSON contains requiresPhotoCheck
    @Test func testStepSchemaJSONContainsRequiresPhotoCheck() {
        #expect(PromptBuilder.stepSchemaJSON().contains("requiresPhotoCheck"))
    }

    // 3. equipmentClause returns empty string when no equipment preference is set
    @Test func testEquipmentClauseEmptyWhenNoPreference() {
        // Clear equipment preferences via UserDefaults so the clause returns ""
        let key = "EquipmentPreferences.enabled"
        let previous = UserDefaults.standard.data(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
        defer {
            if let prev = previous {
                UserDefaults.standard.set(prev, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        #expect(PromptBuilder.equipmentClause() == "")
    }

    // 4. tasteClause preserves trailing space
    @Test func testTasteClausePreservesTrailingSpace() {
        let ctx = PromptContext(tasteClause: "test")
        let result = PromptBuilder.tasteClause(ctx)
        #expect(result.hasSuffix(" "))
        #expect(result == "test ")
    }

    // 5. Empty PromptContext produces empty clauses for all three fields
    @Test func testEmptyContextProducesEmptyClauses() {
        let ctx = PromptContext()
        #expect(PromptBuilder.tasteClause(ctx) == "")
        #expect(PromptBuilder.pantryClause(ctx) == "")
        #expect(PromptBuilder.planningClause(ctx) == "")
    }

    // 6. epicureGroundingClause returns empty when the grounding service returns empty
    @Test func testEpicureGroundingClauseReturnsEmptyWhenServiceReturnsEmpty() {
        // EpicureGrounding with a nil service always returns ""
        let stubGrounding = EpicureGrounding(service: nil)
        let result = PromptBuilder.epicureGroundingClause(for: ["onion", "tomato"], grounding: stubGrounding)
        #expect(result == "")
    }
}
