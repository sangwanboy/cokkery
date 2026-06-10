import SwiftData

/// Drop-in replacement for the scattered `try? context.save()` calls.
/// In DEBUG, a failed save fires `assertionFailure` with file + line so it surfaces immediately.
/// In release builds the failure is still silent — data loss is always possible when the store
/// is full or corrupt, and asserting in production would crash the user.
@MainActor
func save(_ ctx: ModelContext, file: StaticString = #file, line: UInt = #line) {
    do {
        try ctx.save()
    } catch {
        assertionFailure("save failed \(file):\(line) \(error)")
    }
}
