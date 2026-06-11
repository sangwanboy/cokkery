import SwiftUI
import SwiftData

struct CompletionView: View {
    let recipe: RecipeDTO
    let onDone: () -> Void

    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var context
    @Query private var existingRecipes: [Recipe]
    @Query(filter: #Predicate<PantryItem> { !$0.isDepleted })
    private var activePantryItems: [PantryItem]
    @State private var saved = false
    @State private var heroImageData: Data?
    @State private var heroLoading = false
    @State private var heroError: String?
    /// Continuation fed by the `.onChange(of: existingModel?.heroImageData)` modifier below.
    /// Allows `generateHeroIfNeeded` to `await` a reactive back-write signal with a timeout
    /// instead of sleeping for a fixed duration.
    @State private var heroDataContinuation: AsyncStream<Data>.Continuation?
    @State private var pendingRating: Int? = nil
    @State private var pendingNotes: String = ""
    @State private var showDepletionSheet = false
    @State private var depletionItems: [PantryItem] = []
    @State private var depletionShownThisSession = false
    @State private var isPreparingShare = false
    @State private var showShareSheet = false
    @State private var shareItems: [Any] = []

    private var existingModel: Recipe? {
        existingRecipes.first(where: { $0.id == recipe.id })
    }
    private var isFavorited: Bool {
        saved || existingModel?.isSaved == true
    }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            // Radial glow
            RadialGradient(
                colors: [AppColor.accent.opacity(0.18), AppColor.accent.opacity(0)],
                center: .top,
                startRadius: 0,
                endRadius: 190
            )
            .frame(width: 380, height: 380)
            .offset(y: -40)
            .allowsHitTesting(false)

            // Confetti
            ConfettiView()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Header
                VStack(spacing: 10) {
                    MicroLabel(text: "Dish complete")
                    Text("You made \(Text(recipe.name).foregroundStyle(AppColor.accent))")
                        .font(AppFont.display(34, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                        .kerning(-1)
                        .multilineTextAlignment(.center)
                    Text("That looked beautiful. Save it for next time, or share what you cooked.")
                        .font(AppFont.text(15, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.top, 4)
                }
                .padding(.top, 80)
                .padding(.horizontal, 24)

                Spacer(minLength: 0)

                heroView
                    .padding(.bottom, 40)

                Spacer(minLength: 0)

                actions
                    .padding(.horizontal, AppSpacing.edge)
                    .padding(.bottom, 50)
            }
        }
        .preferredColorScheme(nil)
        .task { await generateHeroIfNeeded() }
        // If the back-write from HomeView lands while we're rendering (or even mid-generate),
        // pick it up reactively instead of waiting for a fresh fetch.
        // Also feeds `heroDataContinuation` so `generateHeroIfNeeded` can await the signal.
        .onChange(of: existingModel?.heroImageData) { _, newData in
            if let data = newData {
                heroDataContinuation?.yield(data)
                heroDataContinuation?.finish()
                if heroImageData == nil { heroImageData = data }
            }
        }
        .sheet(isPresented: $showDepletionSheet) {
            PantryDepletionView(
                recipe: recipe,
                matchedItems: depletionItems,
                onDone: { showDepletionSheet = false }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareItems)
        }
    }

    @ViewBuilder
    private var heroView: some View {
        if let data = heroImageData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 240, height: 240)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                .shadow(color: AppColor.accentPress.opacity(0.3), radius: 30, y: 20)
                .accessibilityLabel("Photo of \(recipe.name)")
        } else {
            ZStack {
                PlateHero()
                if heroLoading {
                    Circle()
                        .fill(Color.primary.opacity(0.15))
                        .frame(width: 240, height: 240)
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .scaleEffect(1.3)
                }
            }
        }
    }

    private func generateHeroIfNeeded() async {
        // If the persisted Recipe already has an image (generated earlier in the suggestions
        // flow), reuse it — Gemini doesn't need to generate it twice.
        if let cached = existingModel?.heroImageData {
            heroImageData = cached
            return
        }

        // Observe the reactive back-write signal with a 10s cap.
        // The `.onChange(of: existingModel?.heroImageData)` modifier (above) feeds
        // `heroDataContinuation` on the @MainActor thread whenever SwiftData pushes a write
        // from any `RecipeImageService` path. We await that signal here instead of sleeping.
        let observed: Data? = await withTaskGroup(of: Data?.self) { group in
            group.addTask { @MainActor in
                await AsyncStream<Data> { continuation in
                    self.heroDataContinuation = continuation
                }.first(where: { _ in true })
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return nil   // timeout arm
            }
            let result = await group.next()
            group.cancelAll()
            await MainActor.run { self.heroDataContinuation = nil }
            return result ?? nil
        }
        if let data = observed {
            heroImageData = data
            return
        }

        // Timeout path: fire a fresh generation only if still nil.
        guard heroImageData == nil, !heroLoading else { return }
        heroLoading = true
        defer { heroLoading = false }
        do {
            let data = try await env.apiClient.generateDishImage(recipe: recipe)
            // Final check: while we were awaiting Gemini, the back-write may have landed.
            // Prefer the existing cached image to avoid an unnecessary write.
            if let cached = existingModel?.heroImageData {
                heroImageData = cached
                return
            }
            heroImageData = data
            // Persist on the Recipe model so Recent + Favorites can show it later, and so
            // we don't regenerate next time the user opens this dish.
            if let model = existingModel {
                model.heroImageData = data
            } else {
                let model = Recipe(dto: recipe)
                model.heroImageData = data
                context.insert(model)
            }
            save(context)
        } catch {
            heroError = error.localizedDescription
            // Silent fallback to the gradient plate.
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            // Star rating row — 5 tappable stars
            HStack(spacing: 12) {
                ForEach(1...5, id: \.self) { star in
                    Image(systemName: (pendingRating ?? 0) >= star ? "star.fill" : "star")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle((pendingRating ?? 0) >= star ? AppColor.accent : AppColor.textMuted)
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            pendingRating = star
                            persistRatingAndNotes()
                            if !depletionShownThisSession {
                                let matched = PantryService.shared.matchedPantryItems(
                                    for: recipe.matchedIngredients + recipe.missingIngredients,
                                    in: activePantryItems
                                )
                                if !matched.isEmpty {
                                    depletionItems = matched
                                    showDepletionSheet = true
                                    depletionShownThisSession = true
                                }
                            }
                        }
                }
            }
            .accessibilityLabel("Rate this cook")

            // Optional notes field (single-line, appears after rating)
            if pendingRating != nil {
                TextField("Add a note (optional)", text: $pendingNotes)
                    .font(AppFont.text(14, weight: .regular))
                    .foregroundStyle(AppColor.textPrimary)
                    .padding(.horizontal, AppSpacing.smPlus)
                    .padding(.vertical, AppSpacing.sm)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 10))
                    .onSubmit { persistRatingAndNotes() }
                    .onChange(of: pendingNotes) { _, _ in persistRatingAndNotes() }
            }

            // Share button — waits for heroImageData; gradient fallback after 5s
            Button {
                shareItem()
            } label: {
                Label(isPreparingShare ? "Preparing…" : "Share dish",
                      systemImage: isPreparingShare ? "hourglass" : "square.and.arrow.up")
            }
            .disabled(isPreparingShare)
            .accessibilityLabel(isPreparingShare ? "Preparing share" : "Share this dish")

            PrimaryButton(
                isFavorited ? "Favorited" : "Add to favorites",
                systemIcon: isFavorited ? "heart.fill" : "heart"
            ) {
                toggleFavorite()
            }
            HStack {
                Spacer()
                GhostButton("Done", tone: .muted) { onDone() }
            }
            .padding(.horizontal, 6)
        }
    }

    /// Writes the pending rating + notes to the most recent CookingSession for this recipe.
    /// Called on star tap and on notes onChange. Does NOT create a new session — the session
    /// was already created by CookingModeView.persistOrResumeSession before completion.
    private func persistRatingAndNotes() {
        let sessions = (try? context.fetch(
            FetchDescriptor<CookingSession>(
                predicate: #Predicate { $0.recipeID == recipe.id && $0.isComplete == true },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
        )) ?? []
        guard let session = sessions.first else { return }
        session.rating = pendingRating
        session.notes = pendingNotes.isEmpty ? nil : pendingNotes
        save(context)
    }

    private func shareItem() {
        isPreparingShare = true
        Task {
            // Wait up to 5s for the hero image; fall back to nil if still unavailable.
            let deadline = Date().addingTimeInterval(5)
            while heroImageData == nil, Date() < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            }
            var items: [Any] = ["\(recipe.name) — made with Cokkery"]
            if let data = heroImageData,
               let composed = compositeWithWatermark(data) {
                items.insert(composed, at: 0)
            }
            shareItems = items
            isPreparingShare = false
            showShareSheet = true
        }
    }

    private func compositeWithWatermark(_ imageData: Data) -> UIImage? {
        guard let base = UIImage(data: imageData) else { return nil }
        let renderer = UIGraphicsImageRenderer(size: base.size)
        return renderer.image { _ in
            base.draw(at: .zero)
            let text = "Cokkery"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: base.size.width * 0.04, weight: .semibold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.75)
            ]
            let size = text.size(withAttributes: attrs)
            let margin = base.size.width * 0.03
            text.draw(at: CGPoint(
                x: base.size.width - size.width - margin,
                y: base.size.height - size.height - margin
            ), withAttributes: attrs)
        }
    }

    private func toggleFavorite() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if let existing = existingModel {
            existing.isSaved.toggle()
            saved = existing.isSaved
        } else {
            let recipeModel = Recipe(dto: recipe)
            recipeModel.isSaved = true
            if let data = heroImageData { recipeModel.heroImageData = data }
            context.insert(recipeModel)
            saved = true
        }
        save(context)
    }
}

#Preview {
    CompletionView(recipe: MockRecipes.lemonGarlicPasta, onDone: {})
        .modelContainer(for: [Recipe.self, CookingStep.self], inMemory: true)
}
