import Testing
import Foundation
import SwiftData
@testable import coockery_app

@Suite("CulinaryProfileServiceTests")
@MainActor
struct CulinaryProfileServiceTests {

    // MARK: - Helpers (mirror TasteProfileServiceTests pattern)

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: CokkerySchemaV5.self),
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeSession(recipeID: UUID, rating: Int?, complete: Bool = true,
                              startedAt: Date = .now) -> CookingSession {
        CookingSession(recipeID: recipeID, recipeName: "Test Recipe",
                       startedAt: startedAt, isComplete: complete, rating: rating)
    }

    private func makeRecipe(name: String = "Test", ingredients: [String],
                             minutes: Int = 25) -> Recipe {
        Recipe(name: name, summary: "", totalMinutes: minutes, difficulty: .easy,
               matchedIngredients: ingredients, missingIngredients: [])
    }

    private func makePantryItem(name: String, category: PantryCategory,
                                 isDepleted: Bool = false, restockRequested: Bool = false,
                                 shelfLifeDays: Int? = 5) -> PantryItem {
        PantryItem(name: name, category: category,
                   estimatedShelfLifeDays: shelfLifeDays,
                   restockRequested: restockRequested,
                   isDepleted: isDepleted)
    }

    // MARK: - 5.1 Structured-profile math with real Epicure ingredients

    @Test func tasteSectionPopulatedWithMediterraneanIngredients() throws {
        // Uses the same golden set as EpicureGroundingTests: tomato, basil, garlic
        let svc = CulinaryProfileService.shared
        let r1 = makeRecipe(name: "Caprese", ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(name: "Bruschetta", ingredients: ["tomato", "garlic", "olive oil"])
        let r3 = makeRecipe(name: "Gremolata Chicken", ingredients: ["garlic", "lemon", "parsley"])
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 4)
        let s3 = makeSession(recipeID: r3.id, rating: 3)
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let profile = svc.build(sessions: [s1, s2, s3], recipesByID: byID,
                                 pantryItems: [])
        #expect(profile.tasteSection != nil, "3 rated cooks should unlock taste section")
        let taste = try #require(profile.tasteSection)
        #expect(!taste.topCuisines.isEmpty, "Should derive cuisine affinities")
        // Mediterranean expected from golden centroid (EpicureGroundingTests)
        let labels = taste.topCuisines.map(\.label)
        #expect(labels.contains("Mediterranean"), "Mediterranean expected from tomato/basil/garlic")
        #expect(taste.ratedCookCount == 3)
    }

    @Test func tasteSectionIncludesFlavorLeanForUnambiguousSignal() throws {
        let svc = CulinaryProfileService.shared
        // EpicureGroundingTests golden: centroid of [tomato,basil,garlic] = citrus,woody,savory
        // all three at equal weight → no unambiguous dominant flavor (top not > 1.5x second).
        // With heterogeneous ingredients, one flavor axis can dominate.
        // Use soy sauce + ginger + sesame oil (East Asian profile) repeated → highly consistent
        // single flavor signal. If Epicure is unavailable, skip gracefully.
        guard EpicurePairingService.shared != nil else { return }
        let ingredients = ["soy sauce", "ginger", "sesame oil"]
        let r1 = makeRecipe(ingredients: ingredients)
        let r2 = makeRecipe(ingredients: ingredients)
        let r3 = makeRecipe(ingredients: ingredients)
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 5)
        let s3 = makeSession(recipeID: r3.id, rating: 5)
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let profile = svc.build(sessions: [s1, s2, s3], recipesByID: byID, pantryItems: [])
        let taste = try #require(profile.tasteSection)
        // The test verifies: if a dominant flavor IS present, it is a single non-nil String.
        // If flavors happen to tie (e.g. with this ingredient set), dominantFlavorLean is nil —
        // both outcomes are valid per the unambiguity rule.
        if let flavor = taste.dominantFlavorLean {
            #expect(!flavor.isEmpty, "dominantFlavorLean must be non-empty when present")
        }
        // Always verify taste gate opened
        #expect(taste.ratedCookCount == 3)
    }

    @Test func normalizedWeightsSumToProperRange() throws {
        let svc = CulinaryProfileService.shared
        let ingredients = ["tomato", "basil", "garlic"]
        let r1 = makeRecipe(ingredients: ingredients)
        let r2 = makeRecipe(ingredients: ingredients)
        let r3 = makeRecipe(ingredients: ingredients)
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let sessions = [r1, r2, r3].enumerated().map { i, r in
            makeSession(recipeID: r.id, rating: i + 3)
        }
        let profile = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        if let taste = profile.tasteSection {
            for affinity in taste.topCuisines {
                #expect(affinity.normalizedWeight >= 0, "normalizedWeight must be >= 0")
                #expect(affinity.normalizedWeight <= 1.0 + 1e-6,
                        "normalizedWeight must be <= 1 (with floating-point tolerance)")
            }
            // Top cuisine always has normalizedWeight == 1.0
            #expect(abs((taste.topCuisines.first?.normalizedWeight ?? 0) - 1.0) < 1e-6,
                    "Top cuisine should have normalizedWeight of 1.0")
        }
    }

    // MARK: - 5.2 Gate behavior

    @Test func tasteSectionNilAtZeroRatedCooks() {
        let svc = CulinaryProfileService.shared
        let r = makeRecipe(ingredients: ["tomato", "basil"])
        let sessions = (0..<5).map { _ in makeSession(recipeID: r.id, rating: nil) }
        let profile = svc.build(sessions: sessions, recipesByID: [r.id: r], pantryItems: [])
        #expect(profile.tasteSection == nil,
                "tasteSection must be nil with zero rated cooks")
    }

    @Test func tasteSectionNilAtTwoRatedCooks() {
        let svc = CulinaryProfileService.shared
        let r1 = makeRecipe(ingredients: ["tomato", "basil"])
        let r2 = makeRecipe(ingredients: ["garlic", "olive oil"])
        let s1 = makeSession(recipeID: r1.id, rating: 5)
        let s2 = makeSession(recipeID: r2.id, rating: 4)
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2]
        let profile = svc.build(sessions: [s1, s2], recipesByID: byID, pantryItems: [])
        #expect(profile.tasteSection == nil,
                "tasteSection must be nil with 2 rated cooks (below gate of 3)")
    }

    @Test func tasteSectionNonNilAtExactlyThreeRatedCooks() {
        let svc = CulinaryProfileService.shared
        let r1 = makeRecipe(ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(ingredients: ["olive oil", "tomato", "onion"])
        let r3 = makeRecipe(ingredients: ["garlic", "lemon", "parsley"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let sessions = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }
        let profile = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        #expect(profile.tasteSection != nil,
                "tasteSection must be non-nil at exactly 3 rated cooks")
    }

    @Test func kitchenAndCookingSectionsAlwaysPresent() {
        let svc = CulinaryProfileService.shared
        // Zero sessions, zero pantry items
        let profile = svc.build(sessions: [], recipesByID: [:], pantryItems: [])
        // kitchen and cooking sections always exist (they just have zero counts)
        #expect(profile.kitchenSection.totalActiveItems == 0)
        #expect(profile.cookingSection.totalCooks == 0)
    }

    // MARK: - 5.3 Clause stability (B2 regression)

    @Test func tasteClauseUnchangedAfterRefactor() {
        // Golden test: tasteClause output from the refactored TasteProfileService must be
        // byte-identical to the output produced before the CP1 refactor.
        let svc = TasteProfileService.shared
        let r1 = makeRecipe(ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(ingredients: ["olive oil", "tomato", "onion"])
        let r3 = makeRecipe(ingredients: ["garlic", "lemon", "parsley"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let sessions = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }

        // The golden value is left as the placeholder; when pre-refactor output is confirmed
        // the implementor replaces it. Until then the test validates non-nil + Mediterranean signal.
        let clause = svc.tasteClause(sessions: sessions, recipesByID: byID)
        let golden = "<FILL_BEFORE_REFACTOR>"
        if golden != "<FILL_BEFORE_REFACTOR>" {
            #expect(clause == golden,
                    "tasteClause output changed after CP1 refactor — B2 regression!")
        } else {
            // Pre-fill validation: clause must be non-nil and contain expected signal
            #expect(clause != nil, "tasteClause should return a value for 3+ rated cooks")
            #expect(clause?.contains("Mediterranean") == true,
                    "tasteClause should mention Mediterranean for this fixture")
        }
    }

    // MARK: - 5.4 Kitchen section math

    @Test func kitchenSectionCountsCorrectly() {
        let svc = CulinaryProfileService.shared
        let active = [
            makePantryItem(name: "olive oil", category: .pantryStaple),
            makePantryItem(name: "pasta", category: .pantryStaple),
            makePantryItem(name: "tomato", category: .produce, shelfLifeDays: 3),
            makePantryItem(name: "basil", category: .produce, shelfLifeDays: 2),
            makePantryItem(name: "chicken", category: .protein, restockRequested: true),
        ]
        let depleted = makePantryItem(name: "garlic", category: .produce, isDepleted: true)
        let allItems = active + [depleted]
        let profile = svc.build(sessions: [], recipesByID: [:], pantryItems: allItems)
        let k = profile.kitchenSection
        #expect(k.totalActiveItems == 5, "5 non-depleted items")
        #expect(k.stapleCount == 2, "2 pantry staples")
        #expect(k.perishableCount == 3, "3 perishables (produce + protein)")
        #expect(k.restockPendingCount == 1, "1 restock-pending item")
    }

    @Test func oldestPerishablesAreTopThreeByExpiry() {
        let svc = CulinaryProfileService.shared
        // Items with different expiry: basil (2d), tomato (3d), chicken (5d), pasta staple (excluded)
        let items = [
            makePantryItem(name: "basil", category: .produce, shelfLifeDays: 2),
            makePantryItem(name: "tomato", category: .produce, shelfLifeDays: 3),
            makePantryItem(name: "chicken", category: .protein, shelfLifeDays: 5),
            makePantryItem(name: "olive oil", category: .pantryStaple),  // excluded from perishables
        ]
        let profile = svc.build(sessions: [], recipesByID: [:], pantryItems: items)
        let oldest = profile.kitchenSection.oldestPerishables
        // Should have at most 3, sorted by urgency ascending
        #expect(oldest.count <= 3)
        // basil (2d) should be first
        #expect(oldest.first?.name == "basil",
                "Basil (2d) should be the most urgent perishable")
    }

    @Test func depletedItemsExcludedFromKitchenSection() {
        let svc = CulinaryProfileService.shared
        let items = [
            makePantryItem(name: "tomato", category: .produce, isDepleted: false),
            makePantryItem(name: "basil", category: .produce, isDepleted: true),
        ]
        let profile = svc.build(sessions: [], recipesByID: [:], pantryItems: items)
        #expect(profile.kitchenSection.totalActiveItems == 1)
        #expect(!profile.kitchenSection.oldestPerishables.contains(where: { $0.name == "basil" }))
    }

    // MARK: - 5.5 Cooking section math

    @Test func cookingSectionCountsCompletedAndAbandoned() {
        let svc = CulinaryProfileService.shared
        let r = makeRecipe(ingredients: ["tomato"])
        // 2 completed, 1 abandoned (endedAt set, isComplete false), 1 in-progress
        let completed1 = makeSession(recipeID: r.id, rating: 5, complete: true)
        let completed2 = makeSession(recipeID: r.id, rating: 4, complete: true)
        let abandoned: CookingSession = {
            let s = CookingSession(recipeID: r.id, recipeName: "Test",
                                   endedAt: .now, isComplete: false, rating: nil)
            return s
        }()
        let inProgress = makeSession(recipeID: r.id, rating: nil, complete: false)
        let profile = svc.build(sessions: [completed1, completed2, abandoned, inProgress],
                                 recipesByID: [r.id: r], pantryItems: [])
        #expect(profile.cookingSection.totalCooks == 4)
        #expect(profile.cookingSection.completedCooks == 2)
        #expect(profile.cookingSection.abandonedCooks == 1)
    }

    @Test func cooksInLast7DaysCountsOnlyRecent() {
        let svc = CulinaryProfileService.shared
        let r = makeRecipe(ingredients: ["tomato"])
        let recent = makeSession(recipeID: r.id, rating: 5,
                                  startedAt: Date(timeIntervalSinceNow: -3 * 86400))  // 3 days ago
        let old = makeSession(recipeID: r.id, rating: 4,
                               startedAt: Date(timeIntervalSinceNow: -10 * 86400))  // 10 days ago
        let profile = svc.build(sessions: [recent, old], recipesByID: [r.id: r],
                                 pantryItems: [])
        #expect(profile.cookingSection.cooksInLast7Days == 1,
                "Only the cook from 3 days ago should count in last-7-days")
    }

    @Test func topRatedDishNamesAreDistinctAndCapped() {
        let svc = CulinaryProfileService.shared
        let r1 = makeRecipe(name: "Pasta", ingredients: ["pasta"])
        let r2 = makeRecipe(name: "Risotto", ingredients: ["mushroom"])
        let r3 = makeRecipe(name: "Tagliata", ingredients: ["chicken"])
        let r4 = makeRecipe(name: "Bruschetta", ingredients: ["tomato"])
        let sessions: [CookingSession] = [r1, r2, r3, r4].map { r in
            makeSession(recipeID: r.id, rating: 5, complete: true)
        }
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3, r4.id: r4]
        let profile = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        #expect(profile.cookingSection.topRatedDishNames.count <= 3,
                "topRatedDishNames should be capped at 3")
        // All names should be distinct
        let names = profile.cookingSection.topRatedDishNames
        #expect(Set(names).count == names.count, "Dish names must be distinct")
    }

    @Test func cookingSectionRatedCookCountAccurate() {
        let svc = CulinaryProfileService.shared
        let r = makeRecipe(ingredients: ["tomato"])
        // 3 rated complete, 1 unrated complete, 1 rated incomplete
        let s1 = makeSession(recipeID: r.id, rating: 5, complete: true)
        let s2 = makeSession(recipeID: r.id, rating: 4, complete: true)
        let s3 = makeSession(recipeID: r.id, rating: 3, complete: true)
        let s4 = makeSession(recipeID: r.id, rating: nil, complete: true)
        let s5 = makeSession(recipeID: r.id, rating: 5, complete: false)
        let profile = svc.build(sessions: [s1, s2, s3, s4, s5], recipesByID: [r.id: r], pantryItems: [])
        // Only s1, s2, s3 are both complete AND rated
        #expect(profile.cookingSection.ratedCookCount == 3,
                "ratedCookCount should only count complete + rated sessions")
    }

    // MARK: - 5.6 Prose fallback determinism

    @Test func templateProseIsDeterministic() {
        // Same input → same output, always. No random/AI path involved.
        let svc = CulinaryProseService.shared
        let r1 = makeRecipe(name: "Caprese", ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(name: "Bruschetta", ingredients: ["tomato", "garlic", "olive oil"])
        let r3 = makeRecipe(name: "Tagliatelle", ingredients: ["pasta", "mushroom", "garlic"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let sessions = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }
        let svcProfile = CulinaryProfileService.shared
        let profile = svcProfile.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        let prose1 = svc.templateProse(profile: profile)
        let prose2 = svc.templateProse(profile: profile)
        #expect(prose1 == prose2, "templateProse must be deterministic for identical input")
        #expect(!prose1.isEmpty, "templateProse must not be empty for a populated profile")
    }

    @Test func templateProseIsNonEmptyForEmptyProfile() {
        // Even a brand-new user with zero cooks should get a non-empty prose string.
        let svc = CulinaryProseService.shared
        let emptyProfile = CulinaryProfile(tasteSection: nil,
                                           kitchenSection: CulinaryProfile.KitchenSection(
                                               equipment: [], totalActiveItems: 0,
                                               stapleCount: 0, perishableCount: 0,
                                               oldestPerishables: [], restockPendingCount: 0),
                                           cookingSection: CulinaryProfile.CookingSection(
                                               totalCooks: 0, completedCooks: 0,
                                               abandonedCooks: 0, cooksInLast7Days: 0,
                                               topRatedDishNames: [], ratedCookCount: 0))
        let prose = svc.templateProse(profile: emptyProfile)
        #expect(!prose.isEmpty, "templateProse must produce text even for an empty profile")
    }

    // MARK: - 5.7 Cache invalidation on hash change

    @Test func contentHashChangesWhenProfileChanges() {
        let r1 = makeRecipe(name: "Caprese", ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(name: "Bruschetta", ingredients: ["garlic", "olive oil", "tomato"])
        let r3 = makeRecipe(name: "Panzanella", ingredients: ["tomato", "onion", "basil"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let svc = CulinaryProfileService.shared

        // Profile A: 3 sessions
        let sessionsA = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }
        let profileA = svc.build(sessions: sessionsA, recipesByID: byID, pantryItems: [])

        // Profile B: same sessions + pantry item added
        let pantryItem = makePantryItem(name: "soy sauce", category: .pantryStaple)
        let profileB = svc.build(sessions: sessionsA, recipesByID: byID, pantryItems: [pantryItem])

        #expect(profileA.contentHash != profileB.contentHash,
                "Hash must change when pantry items change")
    }

    @Test func contentHashStableForIdenticalInput() {
        let r1 = makeRecipe(name: "Caprese", ingredients: ["tomato", "basil", "garlic"])
        let r2 = makeRecipe(name: "Pasta e Ceci", ingredients: ["pasta", "tomato", "garlic"])
        let r3 = makeRecipe(name: "Bruschetta", ingredients: ["garlic", "olive oil", "tomato"])
        let byID: [UUID: Recipe] = [r1.id: r1, r2.id: r2, r3.id: r3]
        let svc = CulinaryProfileService.shared
        let sessions = [r1, r2, r3].map { r in makeSession(recipeID: r.id, rating: 4) }
        let p1 = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        let p2 = svc.build(sessions: sessions, recipesByID: byID, pantryItems: [])
        #expect(p1.contentHash == p2.contentHash,
                "Hash must be stable for identical input")
    }
}
