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
        let schema = Schema(versionedSchema: CokkerySchemaV5.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {                                                                 // Tier 1: normal migration
            return try ModelContainer(for: schema, migrationPlan: CokkeryMigrationPlan.self, configurations: [config])
        } catch {
            backupCorruptStore()                                             // Tier 2: back up + recreate
            UserDefaults.standard.set(true, forKey: "ckDataResetOccurred")
            do {
                return try ModelContainer(for: schema, migrationPlan: CokkeryMigrationPlan.self, configurations: [config])
            } catch {
                return try! ModelContainer(for: schema)                      // Tier 3: last resort, fresh store
            }
        }
    }()

    private static func backupCorruptStore() {
        let fm = FileManager.default
        guard let appSupport = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false) else { return }
        let storeURL = appSupport.appendingPathComponent("default.store")
        guard fm.fileExists(atPath: storeURL.path) else { return }
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
        let backup = docs.appendingPathComponent("cokkery-store-backup-\(stamp).sqlite")
        for suffix in ["", "-wal", "-shm"] {                                 // copy main + WAL + SHM siblings
            try? fm.copyItem(at: URL(fileURLWithPath: storeURL.path + suffix),
                             to: URL(fileURLWithPath: backup.path + suffix))
        }
        // Only delete the original store if the primary backup file was actually written.
        // A failed copy (e.g., out of disk space) must not silently wipe the only copy of
        // the user's data.
        guard fm.fileExists(atPath: backup.path) else { return }
        for suffix in ["", "-wal", "-shm"] {                                 // delete corrupt store so recreate succeeds
            try? fm.removeItem(at: URL(fileURLWithPath: storeURL.path + suffix))
        }
    }
}
