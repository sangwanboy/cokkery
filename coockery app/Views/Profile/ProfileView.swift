import SwiftUI
import SwiftData

struct ProfileView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var vertexJSONInput: String = ""
    @State private var existingVertexInfo: String? = nil
    @State private var saveError: String? = nil
    @State private var showSaved = false
    @State private var soundService = TimerSoundService.shared
    @State private var prefs = EquipmentPreferences.shared
    @State private var usage = UsageMeter.shared
    @State private var dinnerReminderOn = false
    @State private var dinnerReminderDenied = false
    @State private var voice = VoiceControlService.shared
    @State private var showPrivacyExplainer = false

    // CP1: Culinary profile queries
    @Query(sort: \CookingSession.startedAt, order: .reverse) private var allSessions: [CookingSession]
    @Query private var allRecipes: [Recipe]
    @Query(filter: #Predicate<PantryItem> { !$0.isDepleted }, sort: \PantryItem.addedAt, order: .forward)
    private var allPantryItems: [PantryItem]

    @State private var culinaryProfile: CulinaryProfile? = nil
    @State private var culinaryProse: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    Text("Profile")
                        .font(AppFont.largeTitle)
                        .foregroundStyle(AppColor.textPrimary)
                        .kerning(-0.8)
                        .padding(.top, 12)

                    culinaryProfileCard
                    cookHistoryCard
                    vertexCard
                    usageCard
                    equipmentCard
                    dinnerReminderCard
                    voiceControlCard
                    privacyCard
                    timerSoundCard
                    Spacer()
                }
                .padding(.horizontal, AppSpacing.edge)
                .padding(.top, 44)
                .padding(.bottom, 120)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppColor.background.ignoresSafeArea())
            .onAppear(perform: refreshExisting)
            .task {
                // Seed the toggle from the actual scheduled state (set directly, not via the
                // binding, so seeding doesn't trigger a schedule/cancel side effect).
                dinnerReminderOn = await NotificationService.shared.isDinnerReminderScheduled()
            }
        }
    }

    // MARK: - CP1: Culinary profile card

    private var culinaryProfileCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Your culinary profile")
                .font(AppFont.headline)
                .foregroundStyle(AppColor.textPrimary)

            // Prose portrait
            if !culinaryProse.isEmpty {
                Text(culinaryProse)
                    .font(AppFont.text(15, weight: .regular))
                    .foregroundStyle(AppColor.textBody)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // Below-gate placeholder
                Text("Rate a few cooks to unlock your taste profile.")
                    .font(AppFont.text(15, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // NavigationLink to full detail
            if let profile = culinaryProfile {
                NavigationLink(destination: CulinaryProfileView(profile: profile)) {
                    HStack {
                        Text("See full profile")
                            .font(AppFont.text(14, weight: .medium))
                            .foregroundStyle(AppColor.accent)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppColor.textMuted)
                    }
                }
                .accessibilityLabel("See full culinary profile")
            }
        }
        .cardStyle(padding: 16)
        .task(id: allSessions.count + allPantryItems.count) {
            await refreshProfile()
        }
    }

    @MainActor
    private func refreshProfile() async {
        let byID = Dictionary(uniqueKeysWithValues: allRecipes.map { ($0.id, $0) })
        let profile = CulinaryProfileService.shared.build(
            sessions: allSessions,
            recipesByID: byID,
            pantryItems: allPantryItems
        )
        culinaryProfile = profile
        culinaryProse = await CulinaryProseService.shared.prose(for: profile)
    }

    /// Cook history navigation — replaces the History tab (C1).
    private var cookHistoryCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Cook history").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
            NavigationLink(destination: HistoryView()) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("View cook history")
                            .font(AppFont.text(15, weight: .medium))
                            .foregroundStyle(AppColor.textPrimary)
                        Text("See all your past sessions, ratings, and notes.")
                            .font(AppFont.footnote)
                            .foregroundStyle(AppColor.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                }
            }
            .accessibilityLabel("Cook history")
        }
        .cardStyle(padding: 16)
    }

    /// Opt-in daily "what's for dinner?" nudge in the late-afternoon decision window.
    /// Permission is requested only when the user flips this on — never unprompted.
    private var dinnerReminderCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Dinner reminder").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
            Toggle(isOn: dinnerBinding) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Daily “what's for dinner?” nudge")
                        .font(AppFont.text(15, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("A reminder at 5pm to snap your fridge before the dinner scramble.")
                        .font(AppFont.footnote)
                        .foregroundStyle(AppColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(AppColor.accent)

            if dinnerReminderDenied {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppColor.error)
                    Text("Notifications are off for Cookery. Turn them on in iOS Settings to use this.")
                        .font(AppFont.footnote)
                        .foregroundStyle(AppColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .cardStyle(padding: 16)
    }

    /// Custom binding so flipping the toggle performs the async schedule/cancel. The getter
    /// reflects `dinnerReminderOn`; the setter drives notification scheduling and reverts the
    /// toggle if the user has denied notification permission.
    private var dinnerBinding: Binding<Bool> {
        Binding(
            get: { dinnerReminderOn },
            set: { newValue in
                dinnerReminderOn = newValue
                Task {
                    if newValue {
                        let ok = await NotificationService.shared.scheduleDailyDinnerReminder()
                        dinnerReminderOn = ok
                        dinnerReminderDenied = !ok
                    } else {
                        NotificationService.shared.cancelDailyDinnerReminder()
                        dinnerReminderDenied = false
                    }
                }
            }
        )
    }

    private var voiceControlCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Hands-free cook mode").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
            Toggle(isOn: Binding(
                get: { VoiceControlService.shared.isEnabled },
                set: { newValue in
                    VoiceControlService.shared.isEnabled = newValue
                    if !newValue { VoiceControlService.shared.stopListening() }
                }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Voice commands while cooking")
                        .font(AppFont.text(15, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Say \u{201C}next step\u{201D}, \u{201C}pause timer\u{201D}, or \u{201C}done\u{201D} to control cooking without touching your phone. Processed on-device \u{2014} nothing is sent anywhere.")
                        .font(AppFont.footnote)
                        .foregroundStyle(AppColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(AppColor.accent)

            if voice.authorizationStatus == .denied {
                HStack(spacing: 6) {
                    Image(systemName: "mic.slash.fill").foregroundStyle(AppColor.error)
                    Text("Microphone access is denied. Enable it in iOS Settings \u{2192} Privacy \u{2192} Microphone.")
                        .font(AppFont.footnote)
                        .foregroundStyle(AppColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private var vertexCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Vertex AI service account").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)

            if let info = existingVertexInfo {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(AppColor.success)
                            Text("Credentials stored")
                                .font(AppFont.text(15, weight: .semibold))
                                .foregroundStyle(AppColor.textPrimary)
                        }
                        Text(info)
                            .font(AppFont.footnote)
                            .foregroundStyle(AppColor.textMuted)
                    }
                    Spacer()
                    GhostButton("Replace", tone: .accent) { existingVertexInfo = nil }
                }
            } else {
                Text("Paste the entire service account JSON below. Stored on this device in the Keychain — never uploaded.")
                    .font(AppFont.footnote)
                    .foregroundStyle(AppColor.textMuted)

                TextEditor(text: $vertexJSONInput)
                    .font(AppFont.text(13, weight: .regular).monospaced())
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous)
                            .fill(AppColor.background)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous)
                            .strokeBorder(AppColor.hairline, lineWidth: 1)
                    )

                HStack(spacing: 8) {
                    SecondaryButton("Paste from clipboard") {
                        if let s = UIPasteboard.general.string { vertexJSONInput = s }
                    }
                    PrimaryButton("Save", isDisabled: vertexJSONInput.isEmpty) {
                        saveVertex()
                    }
                }

                if let err = saveError {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppColor.error)
                        Text(err).font(AppFont.footnote).foregroundStyle(AppColor.errorOnTint)
                    }
                }
                if showSaved {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(AppColor.success)
                        Text("Saved to Keychain").font(AppFont.footnote).foregroundStyle(AppColor.textMuted)
                    }
                }
            }

            Text("Photos go to our cooking AI to read ingredients and check doneness. They aren't stored.")
                .font(AppFont.footnote)
                .foregroundStyle(AppColor.textMuted)
                .padding(.top, 6)
        }
        .cardStyle(padding: 16)
    }

    private var equipmentCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Kitchen equipment").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
            Text("Recipe suggestions are scoped to what you can actually cook. Toggle any to add or remove.")
                .font(AppFont.footnote)
                .foregroundStyle(AppColor.textMuted)
            FlowLayout(spacing: 8) {
                ForEach(CookingEquipment.allCases) { eq in
                    let isOn = prefs.enabled.contains(eq)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(.init(duration: 0.28, bounce: 0.3))) {
                            prefs.toggle(eq)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: eq.systemImage)
                                .font(.system(size: 12, weight: .semibold))
                            Text(eq.displayName)
                                .font(AppFont.text(13, weight: .semibold))
                        }
                        .foregroundStyle(isOn ? .white : AppColor.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule().fill(isOn ? AppColor.accent : AppColor.background)
                        )
                        .overlay(
                            Capsule().strokeBorder(isOn ? .clear : AppColor.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(eq.displayName)
                    .accessibilityAddTraits(isOn ? [.isSelected, .isButton] : .isButton)
                }
            }
            .padding(.top, 4)
        }
        .cardStyle(padding: 16)
    }

    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Privacy").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
            Button {
                showPrivacyExplainer = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("How Cokkery uses your data")
                            .font(AppFont.text(15, weight: .medium))
                            .foregroundStyle(AppColor.textPrimary)
                        Text("On-device AI, taste profile, and Vertex AI explained.")
                            .font(AppFont.text(13, weight: .regular))
                            .foregroundStyle(AppColor.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                }
                .padding(AppSpacing.smPlus)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: AppRadius.card))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("How Cokkery uses your data")
            .sheet(isPresented: $showPrivacyExplainer) { PrivacyExplainerSheet() }
        }
        .cardStyle(padding: 16)
    }

    private var timerSoundCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Timer alarm").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
            Text("Tap a tone to preview. iOS doesn't allow third-party apps to use the built-in Clock alarm ringtones (Apricot, Beacon, etc.) — these are the system sounds available to apps.")
                .font(AppFont.footnote)
                .foregroundStyle(AppColor.textMuted)

            VStack(spacing: 0) {
                ForEach(TimerTone.allCases) { tone in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        soundService.set(tone)
                        soundService.preview(tone)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: soundService.selected == tone ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(soundService.selected == tone ? AppColor.accent : AppColor.textMuted)
                            Text(tone.displayName)
                                .font(AppFont.text(15, weight: .medium))
                                .foregroundStyle(AppColor.textPrimary)
                            Spacer()
                            Image(systemName: "play.circle")
                                .font(.system(size: 18, weight: .regular))
                                .foregroundStyle(AppColor.textMuted)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(tone.displayName) tone")
                    .accessibilityAddTraits(soundService.selected == tone ? [.isSelected, .isButton] : .isButton)
                    if tone != TimerTone.allCases.last {
                        Rectangle().fill(AppColor.hairline).frame(height: 0.5)
                    }
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private var usageCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("AI usage & cost").font(AppFont.headline).foregroundStyle(AppColor.textPrimary)
            Text("Tokens counted from Gemini responses on this device. Cost is an estimate from editable rates — set them to your Vertex AI pricing for an accurate figure.")
                .font(AppFont.footnote)
                .foregroundStyle(AppColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(usage.estimatedCostUSD, format: .currency(code: "USD"))
                    .font(AppFont.text(30, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .contentTransition(.numericText())
                Text("est.").font(AppFont.footnote).foregroundStyle(AppColor.textMuted)
            }
            .padding(.top, 2)

            VStack(spacing: 8) {
                usageRow("Total tokens", usage.totalTokens.formatted())
                usageRow("Input", usage.inputTokens.formatted())
                usageRow("Output", usage.outputTokens.formatted())
                usageRow("Requests", usage.requestCount.formatted())

                if !usage.perModel.isEmpty {
                    Rectangle().fill(AppColor.hairline).frame(height: 0.5).padding(.vertical, 2)
                    ForEach(usage.perModel.sorted(by: { $0.key < $1.key }), id: \.key) { model, totals in
                        usageRow(shortModelName(model), "\((totals.input + totals.output).formatted()) tok")
                    }
                }
            }
            .padding(.top, 2)

            HStack {
                Spacer()
                GhostButton("Reset", tone: .accent) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(.init(duration: 0.3, bounce: 0.2))) { usage.reset() }
                }
            }
        }
        .cardStyle(padding: 16)
    }

    private func usageRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(AppFont.text(15, weight: .medium))
                .foregroundStyle(AppColor.textMuted)
            Spacer()
            Text(value)
                .font(AppFont.text(15, weight: .semibold).monospaced())
                .foregroundStyle(AppColor.textPrimary)
        }
    }

    /// "gemini-3.1-flash-lite" → "flash-lite" for a compact per-model row.
    private func shortModelName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "gemini-3.1-", with: "")
    }

    private func saveVertex() {
        saveError = nil
        let trimmed = vertexJSONInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8) else {
            saveError = "Couldn't read the JSON text."
            return
        }
        do {
            // Validate by decoding the same shape VertexAuth expects.
            let sa = try JSONDecoder().decode(VertexAuth.ServiceAccount.self, from: data)
            try env.keychain.set(trimmed, for: .vertexServiceAccountJSON)
            VertexAuth.shared.invalidateCache()
            vertexJSONInput = ""
            existingVertexInfo = "\(sa.clientEmail) · project \(sa.projectID)"
            showSaved = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { showSaved = false }
        } catch let e as DecodingError {
            saveError = "Not a valid service account JSON (\(humanize(e)))."
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func humanize(_ e: DecodingError) -> String {
        switch e {
        case .keyNotFound(let k, _): return "missing key '\(k.stringValue)'"
        case .typeMismatch(_, let ctx): return "type mismatch at \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
        case .valueNotFound(_, let ctx): return "missing value at \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
        case .dataCorrupted(let ctx): return "data corrupted: \(ctx.debugDescription)"
        @unknown default: return "decode error"
        }
    }

    private func refreshExisting() {
        if let json = env.keychain.get(.vertexServiceAccountJSON),
           let data = json.data(using: .utf8),
           let sa = try? JSONDecoder().decode(VertexAuth.ServiceAccount.self, from: data) {
            existingVertexInfo = "\(sa.clientEmail) · project \(sa.projectID)"
        } else {
            existingVertexInfo = nil
        }
    }
}
