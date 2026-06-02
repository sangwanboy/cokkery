import Foundation
import AudioToolbox
import Observation

/// Library of iOS system sounds the user can pick for the cooking timer "time's up" alert.
///
/// iOS does not expose its built-in **Alarm ringtones** (Apricot, Beacon, etc.) to third-party
/// apps — those live in a sandboxed system library. What *is* accessible: the `AudioServicesPlaySystemSound`
/// catalog (short alert tones identified by `SystemSoundID`). This file ships a curated list of
/// those, played in-app when the timer finishes with the cooking screen on top.
///
/// Local notifications (which fire when the app is backgrounded) still use `.default` — there is
/// no public API to point a `UNNotificationSound` at a system sound ID without bundling the audio.
enum TimerTone: UInt32, CaseIterable, Identifiable {
    case classic   = 1005   // New Mail / classic "ding"
    case tritone   = 1023   // Tritone — the SMS chime
    case glass     = 1025   // Glass
    case chord     = 1030   // Chord
    case hello     = 1033   // Hello
    case crystal   = 1032   // Crystal
    case tink      = 1020   // Tink — short tap
    case suspense  = 1016   // Suspense — three-note rising
    case note      = 1027   // Note
    case bamboo    = 1029   // Bamboo

    var id: UInt32 { rawValue }

    var displayName: String {
        switch self {
        case .classic:  return "Classic"
        case .tritone:  return "Tritone"
        case .glass:    return "Glass"
        case .chord:    return "Chord"
        case .hello:    return "Hello"
        case .crystal:  return "Crystal"
        case .tink:     return "Tink"
        case .suspense: return "Suspense"
        case .note:     return "Note"
        case .bamboo:   return "Bamboo"
        }
    }
}

@MainActor
@Observable
final class TimerSoundService {
    static let shared = TimerSoundService()

    private let key = "cookingTimerSoundID"

    private(set) var selected: TimerTone

    private init() {
        let raw = UInt32(UserDefaults.standard.integer(forKey: key))
        self.selected = TimerTone(rawValue: raw) ?? .classic
    }

    func set(_ tone: TimerTone) {
        selected = tone
        UserDefaults.standard.set(Int(tone.rawValue), forKey: key)
    }

    /// Preview the tone immediately — used when the user taps a row in the picker.
    func preview(_ tone: TimerTone) {
        AudioServicesPlaySystemSound(SystemSoundID(tone.rawValue))
    }

    /// Play the currently-selected tone. Called when a cooking timer hits zero with the
    /// app in the foreground. Background firings still rely on the system notification sound.
    func playSelected() {
        AudioServicesPlaySystemSoundWithCompletion(SystemSoundID(selected.rawValue), nil)
    }
}
