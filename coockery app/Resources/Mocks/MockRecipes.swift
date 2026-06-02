import Foundation

enum MockRecipes {
    static var detectedIngredients: [IngredientDTO] {
        [
            .init(name: "onion", confidence: 0.94),
            .init(name: "garlic", confidence: 0.92),
            .init(name: "lemon", confidence: 0.97),
            .init(name: "tomato", confidence: 0.88),
            .init(name: "spinach", confidence: 0.83),
            .init(name: "olive oil", confidence: 0.79),
            .init(name: "egg", confidence: 0.96),
            .init(name: "mushroom", confidence: 0.88),
            .init(name: "bell pepper", confidence: 0.85),
            .init(name: "rice", confidence: 0.81)
        ]
    }

    static var sample: [RecipeDTO] { [lemonGarlicPasta, mushroomOmelette, vegetableStirFry] }

    static let lemonGarlicPasta = RecipeDTO(
        name: "Lemon garlic pasta",
        summary: "Bright, sharp, weeknight-fast — finishing oil meets pasta water.",
        totalMinutes: 25,
        difficulty: .easy,
        matchedIngredients: ["onion", "garlic", "lemon", "olive oil", "spinach", "tomato", "egg", "mushroom"],
        missingIngredients: ["pasta", "parmesan"],
        steps: [
            .init(order: 1, instruction: "Bring a large pot of salted water to a boil.", label: "Prep the water"),
            .init(order: 2, instruction: "Mince 4 garlic cloves and zest 1 lemon. Reserve the juice.", label: "Prep aromatics"),
            .init(order: 3, instruction: "Place the chicken skin-side down in the hot pan. Don't move it — let a deep golden crust form.", label: "Sear", timerSeconds: 90, requiresPhotoCheck: true, donenessIndicators: "Deep amber crust, no pale spots."),
            .init(order: 4, instruction: "Add pasta and cook until al dente — slightly firm to the bite.", label: "Cook pasta", timerSeconds: 60, requiresPhotoCheck: true, donenessIndicators: "Pasta yields with a thin white core."),
            .init(order: 5, instruction: "Reserve ½ cup pasta water, then drain the rest.", label: "Drain"),
            .init(order: 6, instruction: "Off heat, toss pasta with garlic, lemon zest, juice, and a glug of olive oil.", label: "Combine"),
            .init(order: 7, instruction: "Loosen with pasta water until silky. Taste, salt, finish with parmesan.", label: "Finish"),
            .init(order: 8, instruction: "Plate and eat right away.", label: "Plate")
        ]
    )

    static let mushroomOmelette = RecipeDTO(
        name: "Mushroom omelette",
        summary: "Three eggs, lots of butter, soft folds — no browning.",
        totalMinutes: 12,
        difficulty: .easy,
        matchedIngredients: ["egg", "mushroom", "olive oil", "spinach"],
        missingIngredients: ["butter", "chives"],
        steps: [
            .init(order: 1, instruction: "Slice 6 mushrooms thin. Beat 3 eggs with a pinch of salt.", label: "Prep"),
            .init(order: 2, instruction: "Sauté mushrooms in a pat of butter until they release their water.", label: "Sauté mushrooms", timerSeconds: 60, requiresPhotoCheck: true, donenessIndicators: "Edges browned, pan mostly dry."),
            .init(order: 3, instruction: "Pour eggs in, lower heat. Pull edges to the center as they set.", label: "Cook eggs", timerSeconds: 45, requiresPhotoCheck: true, donenessIndicators: "Top should be just-barely-set and glossy."),
            .init(order: 4, instruction: "Fold in thirds onto the plate. Top with chives.", label: "Fold"),
            .init(order: 5, instruction: "Eat immediately.", label: "Serve")
        ]
    )

    static let vegetableStirFry = RecipeDTO(
        name: "Vegetable stir-fry",
        summary: "Hot pan, fast hands. Don't crowd.",
        totalMinutes: 18,
        difficulty: .medium,
        matchedIngredients: ["onion", "garlic", "bell pepper", "spinach", "olive oil", "mushroom", "rice"],
        missingIngredients: ["soy sauce", "ginger"],
        steps: [
            .init(order: 1, instruction: "Rinse 1 cup rice; cook with 2 cups water until tender.", label: "Cook rice", timerSeconds: 60, requiresPhotoCheck: false),
            .init(order: 2, instruction: "Slice all vegetables into similar-size pieces.", label: "Prep"),
            .init(order: 3, instruction: "Heat oil until it just shimmers. Add aromatics first — 20 seconds.", label: "Aromatics", timerSeconds: 20),
            .init(order: 4, instruction: "Add the hardest vegetables (peppers, onion). Toss constantly.", label: "Hard veg", timerSeconds: 60, requiresPhotoCheck: true, donenessIndicators: "Edges blistered, color brightened."),
            .init(order: 5, instruction: "Add soft veg (mushroom, spinach). Splash of soy sauce.", label: "Soft veg", timerSeconds: 30),
            .init(order: 6, instruction: "Spoon over rice and serve.", label: "Serve")
        ]
    )
}
