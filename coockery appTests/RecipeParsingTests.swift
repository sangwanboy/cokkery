import Testing
import Foundation
@testable import coockery_app

struct RecipeParsingTests {

    private let validJSON = """
    {
      "ingredients": ["onion", "tomato", "garlic"],
      "recipes": [
        {
          "name": "Tomato Pasta",
          "description": "A quick weeknight pasta",
          "totalMinutes": 25,
          "difficulty": "easy",
          "matchedIngredients": ["onion", "tomato", "garlic"],
          "missingIngredients": ["pasta", "olive oil"],
          "steps": [
            {"order": 1, "instruction": "Bring water to a boil.", "timerSeconds": 0, "requiresPhotoCheck": false, "donenessIndicators": null},
            {"order": 2, "instruction": "Add pasta.", "timerSeconds": 540, "requiresPhotoCheck": true, "donenessIndicators": "Al dente."}
          ]
        }
      ]
    }
    """

    private let partialJSON = """
    {
      "recipes": [
        {
          "name": "Half Done",
          "totalMinutes": 10
        }
      ]
    }
    """

    private let malformedJSON = "Sure, here's the JSON: { recipes: [garbage }"

    private let proseWrappedJSON = """
    Here's a great recipe for you!

    ```json
    {
      "recipes": [
        {"name": "Wrapped Pasta", "totalMinutes": 20, "difficulty": "easy", "steps": [{"order": 1, "instruction": "Boil water."}]}
      ]
    }
    ```

    Enjoy!
    """

    @Test func decodesValidJSON() throws {
        let data = validJSON.data(using: .utf8)!
        let payload = try JSONDecoder().decode(RecipeListPayload.self, from: data)
        #expect(payload.recipes.count == 1)
        let recipe = payload.recipes[0]
        #expect(recipe.name == "Tomato Pasta")
        #expect(recipe.summary == "A quick weeknight pasta")
        #expect(recipe.totalMinutes == 25)
        #expect(recipe.difficulty == .easy)
        #expect(recipe.matchedIngredients.count == 3)
        #expect(recipe.missingIngredients.count == 2)
        #expect(recipe.steps.count == 2)
        #expect(recipe.steps[1].timerSeconds == 540)
        #expect(recipe.steps[1].requiresPhotoCheck == true)
    }

    @Test func decodesPartialJSONWithFallbacks() throws {
        let data = partialJSON.data(using: .utf8)!
        let payload = try JSONDecoder().decode(RecipeListPayload.self, from: data)
        #expect(payload.recipes.count == 1)
        let recipe = payload.recipes[0]
        #expect(recipe.name == "Half Done")
        #expect(recipe.totalMinutes == 10)
        #expect(recipe.difficulty == .easy)
        #expect(recipe.matchedIngredients.isEmpty)
        #expect(recipe.steps.isEmpty)
    }

    @Test func malformedJSONFailsToDecode() {
        // Extractor may return a brace-balanced substring, but the contents are not valid JSON,
        // so the decoder should reject it.
        let extracted = RecipeListPayload.extractJSON(from: malformedJSON)
        if let extracted = extracted, let data = extracted.data(using: .utf8) {
            #expect((try? JSONDecoder().decode(RecipeListPayload.self, from: data)) == nil)
        }

        // A string with no brace at all returns nil.
        let none = RecipeListPayload.extractJSON(from: "plain text, no braces")
        #expect(none == nil)

        // A string with an unmatched opening brace returns nil.
        let openOnly = RecipeListPayload.extractJSON(from: "open: { no close")
        #expect(openOnly == nil)
    }

    @Test func extractsJSONFromProse() throws {
        let extracted = RecipeListPayload.extractJSON(from: proseWrappedJSON)
        #expect(extracted != nil)
        let data = extracted!.data(using: .utf8)!
        let payload = try JSONDecoder().decode(RecipeListPayload.self, from: data)
        #expect(payload.recipes.first?.name == "Wrapped Pasta")
    }

    @Test func difficultyParsingFallsBackToEasyWhenInvalid() throws {
        let json = """
        {"recipes": [{"name": "X", "totalMinutes": 5, "difficulty": "ninja"}]}
        """
        let payload = try JSONDecoder().decode(RecipeListPayload.self, from: json.data(using: .utf8)!)
        #expect(payload.recipes.first?.difficulty == .easy)
    }

    @Test func donenessDTOMapsVerdicts() throws {
        let cases: [(String, DonenessResult.Kind)] = [
            ("done", .done),
            ("DONE", .done),
            ("needsMoreTime", .needsMoreTime),
            ("wait", .needsMoreTime),
            ("overcooked", .overcooked),
            ("uncertain", .uncertain),
            ("random", .uncertain)
        ]
        for (verdict, expected) in cases {
            let json = "{\"verdict\":\"\(verdict)\"}"
            let dto = try JSONDecoder().decode(DonenessResultDTO.self, from: json.data(using: .utf8)!)
            #expect(dto.verdict == expected)
        }
    }

    @Test func geminiSSEExtractsTextDelta() {
        let payload = #"{"candidates":[{"content":{"role":"model","parts":[{"text":"Hello"}]}}]}"#
        let delta = GeminiSSE.textDelta(fromDataLine: payload)
        #expect(delta == "Hello")
    }

    @Test func geminiSSEReturnsNilForNonTextEvents() {
        // A candidate with no parts at all.
        let payload = #"{"candidates":[{"content":{"role":"model"}}]}"#
        #expect(GeminiSSE.textDelta(fromDataLine: payload) == nil)
    }
}
