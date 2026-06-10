import XCTest
import Foundation
@testable import coockery_app

// MARK: - Real-network harness

/// Returns true if the device/simulator has a Vertex service-account credential seeded
/// in Keychain (either by the bundled seed on first app launch, or manually via Settings).
/// Nonisolated so it can be called from @Test(.enabled(if:)) trait expressions, which are
/// evaluated in a synchronous nonisolated context at test-discovery time.
/// Tests that require live Gemini calls should use @Test(.enabled(if: quickNetworkAvailable()))
/// to skip gracefully in CI / offline environments.
func quickNetworkAvailable() -> Bool {
    // Two conditions must hold:
    // 1. A service-account JSON exists in Keychain (auth can succeed).
    // 2. Reachability is plausible (basic check: can open a socket to the Vertex endpoint).
    guard KeychainService.shared.get(.vertexServiceAccountJSON) != nil else {
        return false
    }
    // Synchronous hostname reachability probe (< 1s, acceptable in test setup).
    var hints = addrinfo()
    hints.ai_socktype = SOCK_STREAM
    var res: UnsafeMutablePointer<addrinfo>?
    let rc = getaddrinfo("aiplatform.googleapis.com", "443", &hints, &res)
    if rc == 0 { freeaddrinfo(res) }
    return rc == 0
}

/// Builds the real GeminiClient (via AppEnvironment.init()) so tests drive actual
/// Gemini-on-Vertex requests.  The AppEnvironment.init() will auto-seed from the bundled
/// vertex-service-account.json if the Keychain is empty and the bundle ships the file.
@MainActor
func makeRealEnv() -> AppEnvironment {
    AppEnvironment()
}

// MARK: - Test fixture images

enum TestFixtures {
    /// Loads a fixture JPEG from the test bundle's TestFixtures group.
    /// Returns nil (and XCTFails) if the file is missing — keeping tests self-documenting.
    static func loadJPEG(named name: String, file: StaticString = #file, line: UInt = #line) -> Data? {
        // The test bundle includes TestFixtures resources via the pbxproj wiring.
        guard let url = Bundle(for: _TestSupportSentinel.self).url(forResource: name, withExtension: "jpg",
                                                                    subdirectory: "TestFixtures")
                ?? Bundle(for: _TestSupportSentinel.self).url(forResource: name, withExtension: "jpg") else {
            XCTFail("TestFixture '\(name).jpg' not found in test bundle", file: file, line: line)
            return nil
        }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            XCTFail("TestFixture '\(name).jpg' is empty or unreadable", file: file, line: line)
            return nil
        }
        return data
    }

    /// A vegetables scene — suitable for analyzeIngredients tests.
    static var vegetables: Data? { loadJPEG(named: "vegetables") }

    /// A pasta dish — suitable for doneness / recipe chat tests.
    static var pasta: Data? { loadJPEG(named: "pasta") }

    /// Eggs and vegetables scene — suitable for ingredient detection tests.
    static var eggsAndVeggies: Data? { loadJPEG(named: "eggs_and_veggies") }
}

// Private sentinel class — used only so Bundle(for:) can find the test bundle.
private final class _TestSupportSentinel {}
