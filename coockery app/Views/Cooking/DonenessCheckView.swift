import SwiftUI

struct DonenessCheckView: View {
    let recipe: RecipeDTO
    let step: CookingStepDTO
    let onResult: (DonenessResult) -> Void
    let onSkip: () -> Void
    let onCancel: () -> Void

    @Environment(AppEnvironment.self) private var env
    @State private var phase: Phase = .capturing
    @State private var capturedData: Data? = nil
    @State private var result: DonenessResult? = nil
    @State private var verdictAppearScale: CGFloat = AppMotion.punchStart
    @State private var analyzeTask: Task<Void, Never>? = nil

    enum Phase: Equatable { case capturing, analyzing, verdict, error(String) }

    private var isVerdictPhase: Bool {
        if case .verdict = phase { return true }
        return false
    }

    var body: some View {
        ZStack {
            switch phase {
            case .capturing:
                IngredientCaptureView(
                    onCapture: { data in
                        capturedData = data
                        analyze(data: data)
                    },
                    onCancel: { onCancel() },
                    promptText: "Show me how it looks",
                    hideDishField: true
                )
                .onAppear { applyDebugDonenessSeedIfNeeded() }
            case .analyzing:
                analyzingView
            case .verdict:
                verdictView
            case .error(let msg):
                errorView(msg)
            }

            // Skip check escape hatch — only shown during capture/analyzing/error phases.
            // The verdict view has its own action buttons (including Skip check on .uncertain),
            // so we don't render this overlay there. Doing so would mean two "Skip check" buttons
            // sitting on top of each other in the accessibility tree, which trips up automation
            // and is also redundant for a user.
            if !isVerdictPhase {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        GhostButton("Skip check", tone: .muted) { onSkip() }
                            .glassEffect(.regular, in: Capsule())
                            .padding(.trailing, 16)
                            .padding(.bottom, 30)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            analyzeTask?.cancel()
        }
    }

    private var analyzingView: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            VStack(spacing: 18) {
                if let data = capturedData, let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 240, height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
                        .appShadow(.cardLg)
                }
                TypingIndicator()
                Text("Reading the dish…")
                    .font(AppFont.text(14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private var verdictView: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            VStack(spacing: 16) {
                if let data = capturedData, let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 240, height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
                        .appShadow(.cardLg)
                }

                if let result = result {
                    VerdictCard(result: result)
                        .padding(.horizontal, 16)
                        .scaleEffect(verdictAppearScale)
                        .animation(AppMotion.springPunch, value: verdictAppearScale)
                        .onAppear {
                            UINotificationFeedbackGenerator().notificationOccurred(haptic(for: result))
                            withAnimation(AppMotion.springPunch) { verdictAppearScale = 1.0 }
                        }
                }

                actions
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let result = result {
            switch result {
            case .done:
                PrimaryButton("Move to next step", trailingText: "→") {
                    onResult(result)
                }
                GhostButton("Retake photo", tone: .muted) {
                    capturedData = nil
                    phase = .capturing
                    verdictAppearScale = AppMotion.punchStart
                }
            case .needsMoreTime:
                PrimaryButton("Got it, extending timer") { onResult(result) }
                GhostButton("Retake photo", tone: .muted) {
                    capturedData = nil
                    phase = .capturing
                    verdictAppearScale = AppMotion.punchStart
                }
            case .overcooked:
                PrimaryButton("Continue anyway") { onResult(result) }
                GhostButton("Retake photo", tone: .muted) {
                    capturedData = nil
                    phase = .capturing
                    verdictAppearScale = AppMotion.punchStart
                }
            case .uncertain:
                PrimaryButton("Try another photo") {
                    capturedData = nil
                    phase = .capturing
                    verdictAppearScale = AppMotion.punchStart
                }
                GhostButton("Skip check", tone: .muted) { onSkip() }
                    .accessibilityIdentifier("doneness-skip-check")
            }
        }
    }

    private func errorView(_ msg: String) -> some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40)).foregroundStyle(AppColor.error)
                Text("Couldn't read the dish")
                    .font(AppFont.title3).foregroundStyle(.white)
                Text(msg)
                    .font(AppFont.text(14, weight: .regular))
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                PrimaryButton("Try again") {
                    phase = .capturing
                    capturedData = nil
                }
                .padding(.horizontal, 16)
                GhostButton("Skip check", tone: .muted) { onSkip() }
            }
        }
    }

    private func analyze(data: Data) {
        phase = .analyzing
        analyzeTask?.cancel()
        analyzeTask = Task {
            do {
                let r = try await env.apiClient.checkDoneness(imageData: data, step: step, recipeName: recipe.name)
                guard !Task.isCancelled else { return }
                result = r
                phase = .verdict
            } catch {
                guard !Task.isCancelled else { return }
                phase = .error((error as? AIClientError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    /// UI-test hook: when launched with `-CKDebugDonenessImagePath <path>`, auto-load that image
    /// the moment the doneness sheet appears and run analyze, skipping the camera capture UI entirely.
    private func applyDebugDonenessSeedIfNeeded() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-CKDebugDonenessImagePath"), i + 1 < args.count,
              capturedData == nil,
              let data = try? Data(contentsOf: URL(fileURLWithPath: args[i + 1]))
        else { return }
        capturedData = data
        analyze(data: data)
        #endif
    }

    private func haptic(for result: DonenessResult) -> UINotificationFeedbackGenerator.FeedbackType {
        switch result {
        case .done: return .success
        case .needsMoreTime: return .warning
        case .overcooked: return .error
        case .uncertain: return .warning
        }
    }
}
