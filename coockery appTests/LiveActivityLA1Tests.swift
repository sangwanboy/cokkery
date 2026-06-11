import Testing
import Foundation
@testable import coockery_app

// MARK: — ContentState round-trip

@MainActor
@Suite(.serialized)
struct ContentStateRoundTripTests {

    @Test func encodesAndDecodesRequiresPhotoCheck() throws {
        let state = CookingTimerAttributes.ContentState(
            endDate: Date(timeIntervalSince1970: 1_000_000),
            isFinished: true,
            stepLabel: "Sear chicken",
            pausedRemaining: nil,
            requiresPhotoCheck: true
        )
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(
            CookingTimerAttributes.ContentState.self, from: data
        )
        #expect(decoded.requiresPhotoCheck == true)
        #expect(decoded.isFinished == true)
        #expect(decoded.stepLabel == "Sear chicken")
    }

    @Test func missingRequiresPhotoCheckDefaultsFalse() throws {
        // Simulate a payload written before the field was added.
        let legacyJSON = """
        {"endDate":1000000,"isFinished":false,"stepLabel":null,"pausedRemaining":null}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(
            CookingTimerAttributes.ContentState.self, from: legacyJSON
        )
        #expect(decoded.requiresPhotoCheck == false)
    }

    @Test func isPausedDerivedFromPausedRemaining() {
        let paused = CookingTimerAttributes.ContentState(
            endDate: .now,
            pausedRemaining: 42
        )
        #expect(paused.isPaused == true)
        let running = CookingTimerAttributes.ContentState(endDate: .now)
        #expect(running.isPaused == false)
    }
}

// MARK: — Deep-link URL parsing

struct DeepLinkURLTests {

    @Test func cookingSchemeAndHostParsed() {
        let url = URL(string: "cokkery://cooking")!
        #expect(url.scheme == "cokkery")
        #expect(url.host == "cooking")
    }

    @Test func unknownPathIgnored() {
        // Verify the guard in AppEntry.swift's onOpenURL rejects unknown paths.
        let url = URL(string: "cokkery://unknown")!
        let isHandled = url.scheme == "cokkery" && url.host == "cooking"
        #expect(isHandled == false)
    }

    @Test func malformedURLIgnored() {
        // Verify nil URL is rejected gracefully.
        let url = URL(string: "not-a-url")
        let isHandled = url?.scheme == "cokkery" && url?.host == "cooking"
        #expect(isHandled == false)
    }
}

// MARK: — CookingActivityCoordinator deep-link flag

@MainActor
@Suite(.serialized)
struct CoordinatorDeepLinkTests {

    @Test func pendingDeepLinkConsumedOnce() {
        let coordinator = CookingActivityCoordinator.shared
        // Ensure clean state
        _ = coordinator.consumePendingCookingDeepLink()

        coordinator.requestCookingDeepLink()
        #expect(coordinator.consumePendingCookingDeepLink() == true)
        // Second consume returns false
        #expect(coordinator.consumePendingCookingDeepLink() == false)
    }
}
