import Foundation
import SwiftData
import SwiftUI
import Observation

@MainActor
@Observable
final class AppEnvironment {
    private(set) var apiClient: AIClientProtocol

    let keychain = KeychainService.shared

    init() {
        self.apiClient = GeminiClient()

        // Auto-seed from bundle — convenience for personal device installs.
        // If Keychain has no SA JSON yet and the app bundle contains a credentials file,
        // load it once. After the first launch the credential lives in Keychain.
        Self.applyBundleSeedIfNeeded(env: self)

        #if DEBUG
        // UI-test hook: a launch argument can pre-seed the Vertex SA JSON into Keychain,
        // sidestepping the iOS clipboard paste-permission prompt.
        Self.applyDebugLaunchSeed(env: self)
        #endif

        // Warm the on-device pairing model off the main actor so the 2.2 MB block-copy
        // + first BLAS page-in never hitches the first recipe request.
        Task.detached(priority: .utility) {
            _ = EpicurePairingService.shared?.pairingScore("tomato", "basil")
        }
    }

    /// One-time seed from a JSON file shipped inside the app bundle. Looks for
    /// `vertex-service-account.json` under `Resources/Credentials/` in the main bundle.
    /// Only runs if Keychain doesn't already have a credential. Safe to call repeatedly.
    private static func applyBundleSeedIfNeeded(env: AppEnvironment) {
        guard env.keychain.get(.vertexServiceAccountJSON) == nil else { return }
        guard let url = Bundle.main.url(forResource: "vertex-service-account", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = String(data: data, encoding: .utf8) else { return }
        try? env.keychain.set(json, for: .vertexServiceAccountJSON)
    }

    #if DEBUG
    /// Reads `-CKDebugSeedSAJSONPath <path>` from `ProcessInfo.processInfo.arguments` and, if found,
    /// loads the file's contents into Keychain under `.vertexServiceAccountJSON`.
    private static func applyDebugLaunchSeed(env: AppEnvironment) {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-CKDebugSeedSAJSONPath"), i + 1 < args.count {
            let path = args[i + 1]
            if let json = try? String(contentsOfFile: path, encoding: .utf8) {
                try? env.keychain.set(json, for: .vertexServiceAccountJSON)
            }
        }
    }
    #endif

    /// Test-only seam: inject a stub or real AIClient so view models can be unit-tested
    /// without triggering the bundle-seed, debug-seed, or Epicure warm-up paths.
    /// Deliberately minimal — callers (tests) own credential setup.
    init(testClient: AIClientProtocol) {
        self.apiClient = testClient
    }

    static var modelContainer: ModelContainer = {
        let schema = Schema([
            Recipe.self,
            CookingStep.self,
            Ingredient.self,
            ChatMessage.self,
            CookingSession.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }()
}
