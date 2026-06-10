import XCTest

final class coockery_appUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Skip guard for Live-API UI tests
    //
    // These three tests require:
    //   (a) A Vertex service-account JSON at /tmp/vertex-sa.json (seeded by CI / the owner's
    //       dev machine before the run), AND
    //   (b) The launch argument -CKDebugSeedSAJSONPath /tmp/vertex-sa.json, which the tests
    //       add themselves.
    //
    // If /tmp/vertex-sa.json doesn't exist (e.g. a fresh simulator checkout with no credentials),
    // the tests call this helper and throw XCTSkip so they report as SKIPPED rather than FAILED.
    // The non-network testTabBarNavigation is NOT gated behind this check.
    private func skipIfNoCredentialFile(file: StaticString = #file, line: UInt = #line) throws {
        guard FileManager.default.fileExists(atPath: "/tmp/vertex-sa.json") else {
            throw XCTSkip("Skipped: /tmp/vertex-sa.json not present — live Gemini credentials required")
        }
    }

    @MainActor
    func testFullCookingFlow() throws {
        try skipIfNoCredentialFile()
        let app = XCUIApplication()
        app.launchArguments += ["-CKDebugSkipOnboarding"]
        app.launch()

        // Step 1: Home screen
        XCTAssertTrue(app.staticTexts["Cook"].waitForExistence(timeout: 10))
        snapshot(app, named: "01-Home")

        // Step 2: Tap dev mock button to skip the camera (simulator has no real camera)
        let mockButton = app.buttons["dev-mock-button"]
        XCTAssertTrue(mockButton.waitForExistence(timeout: 5), "Dev mock button not found")
        if !mockButton.isHittable { app.swipeUp() }
        mockButton.tap()
        sleep(2) // wait for mock 900ms + sheet animation

        // Snapshot whatever is on screen now (for debugging if assertion below fails)
        snapshot(app, named: "02-After-MockTap")

        // Step 3: Suggestions screen
        XCTAssertTrue(app.staticTexts["Here's what you can make"].waitForExistence(timeout: 10),
                      "Suggestions screen did not appear after mock tap")
        sleep(1)
        snapshot(app, named: "02-Suggestions")

        // Step 4: Tap the best-match recipe
        let firstRecipe = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Lemon garlic pasta'")).firstMatch
        XCTAssertTrue(firstRecipe.waitForExistence(timeout: 5))
        firstRecipe.tap()

        // Step 5: Cooking mode — step 1
        XCTAssertTrue(app.staticTexts["Lemon garlic pasta"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot(app, named: "03-Cooking-Step1")

        // Step 6: Advance through a few steps
        let doneButton = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Done with this step'")).firstMatch
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.tap()
        sleep(1)
        snapshot(app, named: "04-Cooking-Step2")

        doneButton.tap()
        sleep(2) // step 3 has a 90s timer that auto-starts
        snapshot(app, named: "05-Cooking-Step3-Timer")

        // Step 7: Expand chat drawer & send a quick chip
        let chatField = app.textFields["Ask the chef…"]
        if chatField.waitForExistence(timeout: 3) {
            chatField.tap()
            sleep(1)
            snapshot(app, named: "06-Cooking-ChatOpen")
            let chip = app.buttons["Why this step?"]
            if chip.waitForExistence(timeout: 3) {
                chip.tap()
                sleep(3) // streamed mock response
                snapshot(app, named: "07-Cooking-ChatReply")
            }
        }

        // Step 8: Close cooking mode
        let closeButton = app.buttons["Close cooking mode"]
        if closeButton.waitForExistence(timeout: 3) {
            closeButton.tap()
            sleep(1)
        }
    }

    /// Runs against the LIVE Gemini path. The service-account JSON path is passed as a launch
    /// argument; AppEnvironment pre-seeds it into Keychain at startup so we can skip the
    /// clipboard-permission prompt. The test:
    ///   1. Confirms the seed worked by visiting Profile and seeing the "Credentials stored" card.
    ///   2. Returns to Home, triggers the dev mock-suggestion button (which now hits Gemini).
    ///   3. Asserts the Suggestions screen appears with real recipes within a generous window.
    @MainActor
    func testLiveGeminiSmoke() throws {
        try skipIfNoCredentialFile()
        let app = XCUIApplication()
        // The SA JSON path is expected at /tmp/vertex-sa.json — set up by the harness before running.
        app.launchArguments += [
            "-CKDebugSkipOnboarding",
            "-CKDebugSeedSAJSONPath", "/tmp/vertex-sa.json",
            "-CKDebugForceLive"
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["Cook"].waitForExistence(timeout: 10))

        // 1) Profile tab — confirm seed worked
        app.buttons["Profile"].tap()
        sleep(1)
        snapshot(app, named: "Live-01-Profile-seeded")
        XCTAssertTrue(app.staticTexts["Credentials stored"].waitForExistence(timeout: 5),
                      "Launch-arg SA seeding didn't reach Keychain — Profile didn't show 'Credentials stored'.")

        // 2) Back to Home, trigger the mock-ingredients button (the action that uses
        //    env.apiClient.suggestRecipes — now backed by Gemini in live mode).
        app.buttons["Home"].tap()
        sleep(1)
        snapshot(app, named: "Live-02-Home")

        let mockButton = app.buttons["dev-mock-button"]
        XCTAssertTrue(mockButton.waitForExistence(timeout: 5))
        mockButton.tap()

        // Live API typically responds in 3-10 seconds. Give a generous 45s window.
        let suggestionsHeader = app.staticTexts["Here's what you can make"]
        XCTAssertTrue(suggestionsHeader.waitForExistence(timeout: 45),
                      "Live Gemini suggestions did not appear within 45s")
        sleep(2)
        snapshot(app, named: "Live-03-Suggestions-fromGemini")
    }

    /// Comprehensive end-to-end test of every screen against the LIVE Gemini API. Uses launch args
    /// to seed credentials + force live mode + inject test images for camera capture and doneness.
    /// The test is intentionally tolerant: if a particular step is missing (e.g. the recipe
    /// Gemini returns doesn't have a photo-check step), the test logs and continues.
    @MainActor
    func testLiveFullJourney() throws {
        try skipIfNoCredentialFile()
        let app = XCUIApplication()
        app.launchArguments += [
            "-CKDebugSkipOnboarding",
            "-CKDebugSeedSAJSONPath", "/tmp/vertex-sa.json",
            "-CKDebugForceLive",
            "-CKDebugCaptureImagePath", "/tmp/test-ingredients.jpg",
            "-CKDebugDonenessImagePath", "/tmp/test-doneness.png"
        ]
        app.launch()

        // —— Screen 1: Home —————————————————————————————————————————
        XCTAssertTrue(app.staticTexts["Cook"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Snap ingredients"].exists)
        snapshot(app, named: "Journey-01-Home")

        // —— Profile tab: confirm SA seed worked ————————————————————————
        app.buttons["Profile"].tap()
        sleep(1)
        snapshot(app, named: "Journey-02-Profile-Live")
        XCTAssertTrue(app.staticTexts["Credentials stored"].waitForExistence(timeout: 5),
                      "SA seed did not reach Keychain")
        // Mock toggle should be OFF (we forced live)
        let toggle = app.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        // Value "0" means off in iOS switch semantics
        if toggle.value as? String != "0" {
            toggle.tap()
            sleep(1)
        }
        snapshot(app, named: "Journey-03-Profile-MockOff")

        // —— Saved tab —————————————————————————————————————————————
        app.buttons["Saved"].tap()
        sleep(2)
        snapshot(app, named: "Journey-04-Saved-Empty")

        // —— History tab ——————————————————————————————————————————
        app.buttons["History"].tap()
        sleep(2)
        snapshot(app, named: "Journey-05-History-Empty")

        // —— Home: real camera flow ——————————————————————————————————
        app.buttons["Home"].tap()
        sleep(1)
        let cameraBtn = app.buttons["Snap ingredients"]
        XCTAssertTrue(cameraBtn.waitForExistence(timeout: 5))
        cameraBtn.tap()
        sleep(2)
        snapshot(app, named: "Journey-06-Camera-Open")

        // The "Take photo" shutter button
        let shutter = app.buttons["camera-shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 10), "Camera shutter button not found")
        shutter.tap()
        sleep(3) // shutter returns the test image (via -CKDebugCaptureImagePath)
        snapshot(app, named: "Journey-07-Camera-Review")

        // "Use this" confirms the capture. It uses accessibilityLabel "Use this photo".
        let useThis = app.buttons["Use this photo"]
        if !useThis.waitForExistence(timeout: 8) {
            snapshot(app, named: "Journey-07x-NoUseThis")
            XCTFail("'Use this photo' button never appeared after shutter tap")
        }
        useThis.tap()

        // —— Suggestions: real Gemini call ————————————————————————————
        XCTAssertTrue(app.staticTexts["Here's what you can make"].waitForExistence(timeout: 60),
                      "Live Gemini suggestions did not appear within 60s after camera capture")
        sleep(2)
        snapshot(app, named: "Journey-08-Suggestions-Gemini")
        // Wait long enough for the parallel per-recipe image generation to land (5-15s each)
        sleep(18)
        snapshot(app, named: "Journey-08b-Suggestions-WithImages")

        // —— Tap the first recipe card (any of them) —————————————————————
        // The first recipe card will be a Button with accessibility label "<name>, <minutes> minutes, <difficulty>"
        let firstRecipe = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'minutes' AND label CONTAINS[c] 'easy'")).firstMatch
        XCTAssertTrue(firstRecipe.waitForExistence(timeout: 5), "No recipe card found in suggestions")
        let recipeLabel = firstRecipe.label
        firstRecipe.tap()

        // —— Cooking mode: step 1 ————————————————————————————————————
        // The recipe name is in the top bar — find it (any non-empty text near the top)
        sleep(2)
        snapshot(app, named: "Journey-09-Cooking-Step1")

        // Confirm cooking mode is active by looking for "Step 1 of"
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'STEP 1 OF'")).firstMatch.waitForExistence(timeout: 5),
                      "Cooking mode didn't open with Step 1 of N. Recipe was: \(recipeLabel)")

        // —— Chat drawer: focus input → drawer should auto-expand → tap quick chip ——
        let chatField = app.textFields["Ask the chef…"]
        if chatField.waitForExistence(timeout: 3) {
            chatField.tap()
            sleep(2) // drawer expansion animation
            snapshot(app, named: "Journey-10-Cooking-ChatOpen")
            // Now that drawer is expanded, the quick chips should be visible
            let chip = app.buttons["Why this step?"]
            if chip.waitForExistence(timeout: 5) {
                chip.tap()
                sleep(7) // wait for streamed Gemini reply (~3-6s)
                snapshot(app, named: "Journey-11-Cooking-ChatReply")
            } else {
                snapshot(app, named: "Journey-11-Cooking-ChatChipMissing")
            }
            // Dismiss keyboard by tapping the upper-middle of the screen (step card area)
            if app.keyboards.firstMatch.exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
                sleep(1)
            }
            // Collapse the chat drawer so the action buttons below are tappable.
            let collapseBtn = app.buttons["Collapse chat"]
            if collapseBtn.waitForExistence(timeout: 2) {
                collapseBtn.tap()
                sleep(1)
                snapshot(app, named: "Journey-11b-Cooking-ChatCollapsed")
            }
        }

        // —— Advance through steps, capturing doneness check on the first photo-check step ——
        let doneBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Done with this step'")).firstMatch
        var donenessTriggered = false
        for stepIdx in 0..<10 {
            // Before advancing, check if "Check with photo" is visible — if so, trigger doneness
            let checkBtn = app.buttons["Check with photo"]
            if !donenessTriggered, checkBtn.exists, checkBtn.isHittable {
                checkBtn.tap()
                // DonenessCheckView auto-loads the test image via -CKDebugDonenessImagePath
                // and goes straight to analyze → verdict. Wait for the verdict card.
                sleep(10) // Gemini doneness call typically 3-8s
                snapshot(app, named: "Journey-13-Doneness-Verdict")
                // Tap "Move to next step" / "Continue anyway" / "Got it" if visible (advances).
                // If only "Try another photo" + "Skip check" are visible (uncertain verdict),
                // tap Skip check so the test progresses rather than loops.
                let advanceBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Move to next step' OR label CONTAINS[c] 'Continue anyway' OR label CONTAINS[c] 'Got it'")).firstMatch
                if advanceBtn.waitForExistence(timeout: 5) {
                    advanceBtn.tap()
                    sleep(2)
                    snapshot(app, named: "Journey-13b-Doneness-Dismissed")
                } else {
                    let skip = app.buttons["doneness-skip-check"]
                    if skip.waitForExistence(timeout: 3) {
                        skip.tap()
                        sleep(2)
                        snapshot(app, named: "Journey-13b-Doneness-Skipped")
                    }
                }
                donenessTriggered = true
                continue
            }
            if doneBtn.waitForExistence(timeout: 3), doneBtn.isHittable {
                doneBtn.tap()
                sleep(2)
                if stepIdx < 3 {
                    snapshot(app, named: "Journey-12-Cooking-AfterDone\(stepIdx + 1)")
                }
            } else {
                snapshot(app, named: "Journey-12z-NoDoneButton")
                break // probably hit Completion
            }
        }

        // —— Completion screen, if we reached it ——————————————————————
        sleep(2)
        snapshot(app, named: "Journey-14-EndOfLoop")
        if app.staticTexts["Dish complete"].waitForExistence(timeout: 6) {
            snapshot(app, named: "Journey-15-Completion-Initial")
            sleep(12) // wait for Gemini hero image generation (~5-12s)
            snapshot(app, named: "Journey-16-Completion-WithHero")
            let saveBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Save recipe'")).firstMatch
            if saveBtn.waitForExistence(timeout: 3), saveBtn.isHittable {
                saveBtn.tap()
                sleep(2)
                snapshot(app, named: "Journey-17-Completion-Saved")
            }
        }
    }

    @MainActor
    func testTabBarNavigation() throws {
        let app = XCUIApplication()
        // Skip onboarding so the Home tab is visible from launch.
        app.launchArguments += ["-CKDebugSkipOnboarding"]
        app.launch()
        // Wait for the splash to clear and the Home title ("Cook") to appear.
        XCTAssertTrue(app.staticTexts["Cook"].waitForExistence(timeout: 15),
                      "Home title 'Cook' not found — splash did not clear or onboarding was not skipped")

        // Tab labels as declared in RootTabView: "Home", "Favorites", "Pantry", "Profile".
        // History moved to Profile sub-view in C1 (Track C, rank 13).
        for tab in ["Favorites", "Pantry", "Profile", "Home"] {
            let button = app.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 3), "Tab '\(tab)' not found")
            button.tap()
            sleep(1)
            snapshot(app, named: "Tab-\(tab)")
        }
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
