import Foundation
import Speech
import AVFoundation
import Observation

/// On-device voice command service for Cook Mode.
///
/// Uses SFSpeechRecognizer with requiresOnDeviceRecognition = true where the device
/// supports it (Apple Silicon iPhones, A12+). Falls back to server-side recognition
/// on older hardware with a visible indicator change. All audio is discarded after
/// command extraction — no recording is stored.
///
/// Supported commands:
///   "next [step]"            → .next
///   "previous [step]" / "back" / "go back"  → .back
///   "repeat" / "read [step/instruction]"     → .readStep
///   "start timer" / "start [the] timer"      → .startTimer
///   "stop timer" / "stop [the] timer" / "pause timer"  → .stopTimer
///   "done" / "done with this step"           → .done
///
/// Graceful degradation:
///   - Permission denied → isAvailable = false, no listening UI shown
///   - On-device model unavailable → falls back to server-side with a "⚠ Network" indicator
///   - Low confidence (<0.6) → command is ignored silently
///   - Medium confidence (0.6–0.85) → confirmation toast before executing
///   - High confidence (>0.85) → executes immediately
@MainActor
@Observable
final class VoiceControlService {

    // MARK: — Public state

    enum ListeningState {
        case idle           // not listening (feature off or permission denied)
        case requesting     // waiting for permission
        case listening      // actively listening, on-device
        case listeningNetwork  // actively listening, server-side fallback
        case denied         // permission denied — show Settings nudge
    }

    enum Command: Equatable {
        case next
        case back
        case readStep
        case startTimer
        case stopTimer
        case done
    }

    struct PendingCommand {
        let command: Command
        let transcript: String
        let confidence: Float
    }

    enum ConfidenceTier {
        case low        // < 0.6: ignore
        case medium     // 0.6 – 0.85: confirm before executing
        case high       // > 0.85: execute immediately
    }

    private(set) var state: ListeningState = .idle
    /// A command awaiting user confirmation (medium confidence). Nil otherwise.
    /// Internal setter (not private(set)) so tests can inject a pending command directly.
    var pendingConfirmation: PendingCommand? = nil
    /// True when the feature is globally enabled (opt-in toggle in ProfileView).
    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "voiceControl.enabled") }
        set { UserDefaults.standard.set(newValue, forKey: "voiceControl.enabled") }
    }

    // MARK: — Command handler

    /// Set by CookingViewModel to receive executed commands.
    var onCommand: ((Command) -> Void)?

    // MARK: — Private

    private var recognizer: SFSpeechRecognizer?
    private var audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    static let shared = VoiceControlService()
    private init() {}

    // MARK: — Permission

    var authorizationStatus: SFSpeechRecognizerAuthorizationStatus {
        SFSpeechRecognizer.authorizationStatus()
    }

    func requestPermission() async -> Bool {
        state = .requesting
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                Task { @MainActor in
                    switch status {
                    case .authorized:
                        self.state = .idle
                        continuation.resume(returning: true)
                    default:
                        self.state = .denied
                        continuation.resume(returning: false)
                    }
                }
            }
        }
    }

    // MARK: — Start / Stop

    func startListening() async {
        guard isEnabled else { return }
        if SFSpeechRecognizer.authorizationStatus() != .authorized {
            let granted = await requestPermission()
            guard granted else { return }
        }
        let locale = Locale(identifier: "en-US")
        let rec = SFSpeechRecognizer(locale: locale)
        self.recognizer = rec
        let isOnDevice: Bool
        if #available(iOS 26.0, *) {
            isOnDevice = rec?.supportsOnDeviceRecognition ?? false
        } else {
            isOnDevice = false
        }
        if let rec {
            rec.defaultTaskHint = .dictation
        }
        do {
            try configureAudioSession()
            recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
            guard let request = recognitionRequest else { return }
            if isOnDevice, #available(iOS 26.0, *) {
                request.requiresOnDeviceRecognition = true
            }
            request.shouldReportPartialResults = true
            request.taskHint = .dictation

            recognitionTask = recognizer?.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let result {
                        self.processTranscript(result.bestTranscription.formattedString,
                                               isFinal: result.isFinal,
                                               confidence: result.bestTranscription.segments.last?.confidence ?? 0)
                    }
                    if error != nil || result?.isFinal == true {
                        // Capture active state before stopListening() resets it to .idle.
                        let wasListening = self.state == .listening || self.state == .listeningNetwork
                        self.stopListening()
                        // Restart for continuous listening (re-arm after each utterance).
                        // wasListening distinguishes a naturally-ending recognition session
                        // (re-arm) from an external stopListening() triggered by onDisappear
                        // or scenePhase .background (no re-arm in those cases).
                        if wasListening && self.isEnabled {
                            await self.startListening()
                        }
                    }
                }
            }

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.recognitionRequest?.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            state = isOnDevice ? .listening : .listeningNetwork
        } catch {
            state = .idle
        }
    }

    func stopListening() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        recognizer = nil
        if state != .denied { state = .idle }
    }

    // MARK: — Audio session

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        // .playAndRecord: allows simultaneous audio output (timer chimes) and mic input.
        // .defaultToSpeaker: routes output to the built-in speaker rather than the earpiece,
        //   preventing the timer chime from being muted when the mic is active.
        // .duckOthers: reduces background audio (Music, Podcasts) during voice capture.
        try session.setCategory(.playAndRecord,
                                mode: .default,
                                options: [.defaultToSpeaker, .duckOthers, .allowBluetoothHFP])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    // MARK: — Command matching

    private func processTranscript(_ transcript: String, isFinal: Bool, confidence: Float) {
        // Only act on final results (or high-confidence partials for responsiveness).
        guard isFinal || confidence > 0.85 else { return }

        let tier = Self.confidenceTier(confidence)
        guard tier != .low else { return }

        guard let command = Self.matchCommand(transcript) else { return }

        switch tier {
        case .low:
            return   // already guarded above
        case .medium:
            pendingConfirmation = PendingCommand(command: command, transcript: transcript, confidence: confidence)
        case .high:
            onCommand?(command)
        }
    }

    func confirmPendingCommand() {
        guard let pending = pendingConfirmation else { return }
        pendingConfirmation = nil
        onCommand?(pending.command)
    }

    func dismissPendingCommand() {
        pendingConfirmation = nil
    }

    static func confidenceTier(_ score: Float) -> ConfidenceTier {
        if score < 0.6 { return .low }
        if score <= 0.85 { return .medium }
        return .high
    }

    // MARK: — Grammar

    /// Map a transcript string to a command. Case-insensitive, whitespace-normalized.
    /// Returns nil if no command matches — the transcript is ignored.
    static func matchCommand(_ raw: String) -> Command? {
        let text = raw.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)

        guard !text.isEmpty else { return nil }

        // Check in specificity order (most specific first to avoid false matches).
        if text.hasPrefix("done with") || text == "done" || text.hasSuffix("next step and done") {
            return .done
        }
        if text.contains("next step") || text.hasPrefix("next") {
            return .next
        }
        if text.contains("previous step") || text.contains("go back") || text == "back" || text == "previous" {
            return .back
        }
        // Word-boundary "read" check to prevent "readiness", "reading", etc. from matching.
        if text.contains("read step") || text.contains("read instruction") || text == "repeat"
            || text == "read" || text.hasPrefix("read ") || text.contains(" read ") {
            return .readStep
        }
        if text.contains("start timer") || text.contains("start the timer") {
            return .startTimer
        }
        if text.contains("stop timer") || text.contains("stop the timer") ||
           text.contains("pause timer") || text.contains("pause the timer") {
            return .stopTimer
        }
        return nil
    }
}
