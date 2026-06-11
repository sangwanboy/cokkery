import SwiftUI
import SwiftData
import UIKit

struct CookingModeView: View {
    let recipe: RecipeDTO
    var heroImageData: Data? = nil
    let onClose: () -> Void

    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var vm: CookingViewModel?
    @State private var chatExpanded = false
    @State private var session: CookingSession?
    @State private var keyboardHeight: CGFloat = 0

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            if let vm = vm {
                content(vm: vm)
                    .onChange(of: vm.currentStepIndex) { _, newIndex in
                        session?.currentStepIndex = newIndex
                        save(context)
                    }
                    .onChange(of: vm.showCompletion) { _, isComplete in
                        if isComplete {
                            session?.isComplete = true
                            session?.endedAt = .now
                            save(context)
                        }
                    }
            } else {
                ProgressView()
                    .onAppear {
                        let model = CookingViewModel(recipe: recipe, env: env)
                        vm = model
                        persistOrResumeSession()
                        // Wire the chat transcript persistence once the session is established.
                        if let sid = session?.id {
                            model.chat.configure(sessionID: sid, modelContext: context)
                            model.chat.loadTranscript()
                        }
                        // The "Check in" Live Activity intent may have fired before the view
                        // was on screen (cold-launch from Lock Screen). Consume any queued
                        // request so the doneness sheet opens immediately.
                        model.consumePendingLiveActivityRequests()
                    }
            }
        }
        // The whole screen opts out of SwiftUI's default keyboard avoidance — otherwise the
        // system lifts the entire ZStack by the keyboard height AND we add another keyboardHeight
        // padding to the drawer, sending the drawer flying past the top of the screen.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            Task { await VoiceControlService.shared.startListening() }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            VoiceControlService.shared.stopListening()
            vm?.unregisterLiveActivityHandlers()
            vm?.timer.stop()
            // Mark the session as abandoned so the "Resume cooking" card
            // on Home disappears immediately rather than waiting for the
            // next call to persistOrResumeSession().
            if session?.isComplete == false {
                session?.endedAt = .now
                save(context)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                vm?.consumePendingLiveActivityRequests()
                // Re-arm voice control after a background/foreground cycle.
                // stopListening() is called on .background; startListening() is guarded
                // by isEnabled and authorization, so it's safe to call unconditionally here.
                Task { await VoiceControlService.shared.startListening() }
            case .background:
                // Restore idle timer immediately on background so a force-quit (which
                // transitions to background without triggering onDisappear) doesn't leave
                // the screen permanently awake on next launch.
                UIApplication.shared.isIdleTimerDisabled = false
                VoiceControlService.shared.stopListening()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                let keyWindow = UIApplication.shared.connectedScenes
                    .compactMap { ($0 as? UIWindowScene)?.windows.first(where: { $0.isKeyWindow }) }
                    .first
                let screenHeight = keyWindow?.windowScene?.screen.bounds.height ?? frame.origin.y + frame.height
                let bottomInset = keyWindow?.safeAreaInsets.bottom ?? 0
                let raw = screenHeight - frame.origin.y - bottomInset
                keyboardHeight = max(0, raw)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
    }

    private func persistOrResumeSession() {
        let recipeID = recipe.id
        // Resume an existing in-progress session for THIS recipe if one exists.
        // Abandoned sessions (endedAt != nil) are NOT resumed — they already ended.
        let descriptor = FetchDescriptor<CookingSession>(
            predicate: #Predicate { $0.recipeID == recipeID && $0.isComplete == false && $0.endedAt == nil }
        )
        if let existing = try? context.fetch(descriptor).first {
            session = existing
            // Backfill the hero image on the Recipe model if a newer entry-point now has one.
            let recipeDesc = FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == recipeID })
            if let recipeModel = try? context.fetch(recipeDesc).first,
               recipeModel.heroImageData == nil,
               let data = heroImageData {
                recipeModel.heroImageData = data
                save(context)
            }
            if let vm = vm {
                let target = min(max(0, existing.currentStepIndex), vm.sortedSteps.count - 1)
                while vm.currentStepIndex < target { vm.advanceStep() }
            }
            return
        }
        // Abandon any OTHER stale in-progress sessions (different recipes) — otherwise the Home
        // "Resume cooking" card piles up. Only set endedAt, leave isComplete = false so they
        // appear in History as abandoned (amber "Paused" pill) rather than forged completions.
        let staleDescriptor = FetchDescriptor<CookingSession>(
            predicate: #Predicate { $0.isComplete == false && $0.endedAt == nil }
        )
        if let stale = try? context.fetch(staleDescriptor) {
            for s in stale {
                s.endedAt = .now
                // isComplete stays false — status computed prop will return .abandoned
            }
        }
        // Persist the Recipe itself if it isn't already in the store — otherwise the resume-card
        // tap can't find it later and silently does nothing. We don't require saving from Completion.
        let recipeDescriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == recipeID })
        if let existingRecipe = try? context.fetch(recipeDescriptor).first {
            // Existing model in store — backfill the hero image if missing, so Gemini won't be
            // asked to regenerate it later.
            if existingRecipe.heroImageData == nil, let data = heroImageData {
                existingRecipe.heroImageData = data
            }
        } else {
            let recipeModel = Recipe(dto: recipe)
            recipeModel.heroImageData = heroImageData
            context.insert(recipeModel)
        }
        let new = CookingSession(recipeID: recipe.id, recipeName: recipe.name)
        context.insert(new)
        save(context)
        session = new
    }

    @ViewBuilder
    private func content(vm: CookingViewModel) -> some View {
        @Bindable var bindableVM = vm
        ZStack(alignment: .bottom) {
            // Top to bottom: top bar, step card, timer, action row
            VStack(spacing: 0) {
                topBar(vm: vm)
                    .padding(.horizontal, 16)
                    .padding(.top, 60)
                    .padding(.bottom, 12)

                StepCard(
                    stepNumber: vm.currentStepIndex + 1,
                    label: vm.currentStep.label,
                    instruction: vm.currentStep.instruction
                )
                .padding(.horizontal, AppSpacing.edge)
                .padding(.top, 4)
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .opacity
                ))
                .id(vm.currentStepIndex)

                if vm.currentStep.timerSeconds > 0 {
                    timerSection(vm: vm)
                        .padding(.top, 16)
                } else {
                    Spacer(minLength: 16)
                }

                actionRow(vm: vm)
                    .padding(.horizontal, AppSpacing.edge)
                    .padding(.top, 12)

                Spacer(minLength: 180)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(AppMotion.spring, value: vm.currentStepIndex)
            .ignoresSafeArea(.keyboard, edges: .bottom)

            // Chat drawer
            ChatDrawer(chat: vm.chat, isExpanded: $chatExpanded,
                       quickChips: vm.contextualChips,
                       keyboardHeight: keyboardHeight)
                .padding(.bottom, keyboardHeight)
                .animation(.easeOut(duration: 0.25), value: keyboardHeight)
        }
        .overlay(alignment: .top) {
            if let pending = VoiceControlService.shared.pendingConfirmation {
                confirmationToast(pending: pending)
                    .padding(.top, 120)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .animation(AppMotion.spring, value: VoiceControlService.shared.pendingConfirmation != nil)
            }
        }
        .sensoryFeedback(.success, trigger: vm.stepCompletedTrigger)
        .sensoryFeedback(.warning, trigger: vm.timerFinishedTrigger)
        .fullScreenCover(isPresented: $bindableVM.showDonenessCheck) {
            DonenessCheckView(
                recipe: recipe,
                step: vm.currentStep,
                onResult: { vm.handleDoneness($0) },
                onSkip: { vm.skipDonenessCheck() },
                onCancel: { vm.dismissDonenessCheck() }
            )
        }
        .fullScreenCover(isPresented: $bindableVM.showCompletion) {
            CompletionView(recipe: recipe, onDone: {
                vm.showCompletion = false
                onClose()
            })
        }
    }

    private func topBar(vm: CookingViewModel) -> some View {
        HStack(alignment: .center) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel("Close cooking mode")
            Spacer()
            VStack(spacing: 2) {
                Text(recipe.name)
                    .font(AppFont.display(15, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)
                MicroLabel(text: "Step \(vm.currentStepIndex + 1) of \(vm.sortedSteps.count)")
            }
            Spacer()
            listeningIndicator
                .frame(width: 36, height: 36)
        }
    }

    @ViewBuilder
    private var listeningIndicator: some View {
        let voice = VoiceControlService.shared
        switch voice.state {
        case .listening:
            // Pulsing mic icon — on-device, green
            Image(systemName: "mic.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppColor.success)
                .frame(width: 36, height: 36)
                .glassEffect(.regular, in: Circle())
                .accessibilityLabel("Listening for voice commands")
        case .listeningNetwork:
            // Network fallback — amber warning
            Image(systemName: "mic.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppColor.warning)
                .frame(width: 36, height: 36)
                .glassEffect(.regular, in: Circle())
                .accessibilityLabel("Listening (network recognition)")
        case .denied:
            // Permission denied — show a small info icon; tapping opens Settings
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Image(systemName: "mic.slash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel("Microphone access denied. Tap to open Settings.")
        case .idle, .requesting:
            Color.clear.frame(width: 36, height: 36)
        }
    }

    private func confirmationToast(pending: VoiceControlService.PendingCommand) -> some View {
        VStack(spacing: 6) {
            Text("Did you say \u{201C}\(pending.transcript)\u{201D}?")
                .font(AppFont.text(14, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)
            HStack(spacing: 12) {
                GhostButton("Yes", tone: .accent) {
                    VoiceControlService.shared.confirmPendingCommand()
                }
                GhostButton("No", tone: .muted) {
                    VoiceControlService.shared.dismissPendingCommand()
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(AppColor.backgroundElevated)
        )
        .appShadow(.cardLg)
        .padding(.horizontal, AppSpacing.edge)
    }

    private func timerSection(vm: CookingViewModel) -> some View {
        VStack(spacing: 10) {
            TimerRing(progress: vm.timer.progress, remaining: vm.timer.remaining, state: vm.timer.state)
            HStack(spacing: 6) {
                Pill(
                    title: vm.timer.state == .running ? "Pause" : "Resume",
                    systemIcon: vm.timer.state == .running ? "pause.fill" : "play.fill",
                    action: { vm.pauseOrResumeTimer() }
                )
                Pill(title: "+1 min", systemIcon: "plus", action: { vm.extendOneMinute() })
                Pill(title: "Reset", systemIcon: "arrow.counterclockwise", action: { vm.resetTimer() })
            }
        }
    }

    private func actionRow(vm: CookingViewModel) -> some View {
        VStack(spacing: 8) {
            // Back navigation — disabled on the first step.
            if vm.currentStepIndex > 0 {
                GhostButton("← Previous step", tone: .muted) {
                    vm.goBack()
                }
            }
            PrimaryButton(
                "Done with this step",
                trailingText: "→",
                action: { vm.advanceStep() }
            )
            // Parsed-timer offer: shown only when the step has no built-in timer AND the
            // parser found a duration. The cook taps to start; it disappears once accepted.
            if let offer = vm.parsedTimerOffer {
                GhostButton("Start \(offer.label) timer", systemIcon: "timer", tone: .accent) {
                    vm.acceptParsedTimerOffer()
                }
            }
            HStack {
                if vm.currentStep.requiresPhotoCheck {
                    GhostButton("Check with photo", systemIcon: "camera.fill", tone: .accent) {
                        vm.presentDonenessCheck()
                    }
                    Spacer()
                    GhostButton("Skip check", tone: .muted) {
                        vm.skipDonenessCheck()
                    }
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 6)
        }
    }
}
