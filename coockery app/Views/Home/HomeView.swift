import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Recipe.createdAt, order: .reverse) private var allRecipes: [Recipe]
    @Query(filter: #Predicate<CookingSession> { $0.isComplete == false && $0.endedAt == nil }, sort: \CookingSession.startedAt, order: .reverse) private var activeSessions: [CookingSession]
    @Query(filter: #Predicate<PantryItem> { !$0.isDepleted }, sort: \PantryItem.addedAt, order: .forward)
    private var allPantryItems: [PantryItem]

    @State private var vm: HomeViewModel?
    @State private var showCamera = false
    @State private var pressedCamera = false
    @State private var activeSession: ActiveSession?
    /// Drives the chat-based recipe discovery cover. Set from the dish-text path
    /// (camera sheet's `onTextSearch`), the photo path (verification's `onFindRecipes`),
    /// or the "Chat with the chef" Home CTA.
    @State private var chatPayload: ChatPayload?
    @State private var showSettings = false
    @State private var showAllRecipes = false
    @State private var showDinnerPlanning = false
    @State private var dinnerPlanStore = DinnerPlanStore.shared
    /// Controls the ingredient-verification sheet that appears between analyze and suggest.
    @State private var showVerification = false
    /// Long-press a recipe → opens full-screen preview.
    @State private var previewPayload: RecipePreviewPayload?

    struct ChatPayload: Identifiable {
        let id = UUID()
        let entry: RecipeChatView.Entry
    }

    struct ActiveSession: Identifiable {
        let id = UUID()
        let recipe: RecipeDTO
        let heroImageData: Data?
    }

    private var resumableSession: CookingSession? { activeSessions.first }

    private var recentRecipes: [Recipe] {
        Array(allRecipes.prefix(6))
    }

    private var useItUpItems: [PantryItem] {
        allPantryItems
            .filter { $0.category != .pantryStaple && $0.estimatedExpiryDate != nil }
            .sorted { ($0.daysUntilExpiry ?? Int.max) < ($1.daysUntilExpiry ?? Int.max) }
            .prefix(3)
            .filter { ($0.daysUntilExpiry ?? Int.max) <= 7 }  // only show if within 1 week
            .map { $0 }
    }

    var body: some View {
        ZStack {
            ScrollView {
                VStack(spacing: 0) {
                    topBar
                    titleBlock
                    if let session = resumableSession {
                        resumeCard(session: session)
                            .padding(.horizontal, AppSpacing.edge)
                            .padding(.top, 16)
                    }
                    if let todaysPlan = dinnerPlanStore.todaysPlan {
                        todaysPlanChip(plan: todaysPlan)
                            .padding(.horizontal, AppSpacing.edge)
                            .padding(.top, 16)
                    }
                    if !useItUpItems.isEmpty {
                        useItUpSection
                            .padding(.horizontal, AppSpacing.edge)
                            .padding(.top, 16)
                    }
                    heroCTA
                    if !recentRecipes.isEmpty {
                        recentCarousel
                    }
                    Spacer(minLength: 40)
                }
            }
            .background(HomeBackground())
            // Reserve space below scroll content for the iOS 26 floating capsule tab bar.
            // Without this, when home content is short (empty-state: no recent recipes), the
            // "Snap ingredients" subtitle + "Chat with the chef" button render directly
            // under the bar's glass and appear ghosted/clipped.
            .contentMargins(.bottom, 110, for: .scrollContent)

            // Loading overlay during analyze + suggest. Without this the user sees a long
            // silent pause after the camera dismisses while Gemini is working.
            if let v = vm, v.isAnalyzing {
                analyzeOverlay
                    .transition(.opacity)
            }

            // Error toast when analyze fails
            if let v = vm, let err = v.error, !v.isAnalyzing {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppColor.error)
                        Text(err)
                            .font(AppFont.text(13, weight: .medium))
                            .foregroundStyle(AppColor.textPrimary)
                            .lineLimit(3)
                        Spacer()
                        Button { vm?.error = nil } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(AppColor.textMuted)
                        }
                    }
                    .padding(12)
                    .background(AppColor.backgroundElevated)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
                    .appShadow(.cardLg)
                    .padding(.horizontal, AppSpacing.edge)
                    .padding(.bottom, 110)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(AppMotion.spring, value: vm?.isAnalyzing)
        .animation(AppMotion.spring, value: vm?.error)
        .task {
            if vm == nil { vm = HomeViewModel(env: env) }
            // Consume any deep-link that arrived before HomeView was on screen
            // (cold-launch from Live Activity tap).
            if CookingActivityCoordinator.shared.consumePendingCookingDeepLink() {
                openActiveCookingSession()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active,
               CookingActivityCoordinator.shared.consumePendingCookingDeepLink() {
                openActiveCookingSession()
            }
        }
        .sheet(isPresented: $showCamera) {
            IngredientCaptureView { imageData in
                showCamera = false
                Task {
                    let viewModel = vm ?? HomeViewModel(env: env)
                    if vm == nil { vm = viewModel }
                    // Analyze first, then open verification so the user can fix the list
                    // before the chat opens with that anchor.
                    let ok = await viewModel.analyze(imageData: imageData)
                    if ok, !viewModel.detectedIngredients.isEmpty {
                        showVerification = true
                    }
                }
            } onTextSearch: { query in
                showCamera = false
                // Defer one runloop tick so the camera sheet finishes dismissing before
                // the chat cover begins presenting — two covers can't co-animate.
                DispatchQueue.main.async {
                    chatPayload = ChatPayload(entry: .dish(query))
                }
            } onCancel: {
                showCamera = false
            }
        }
        .sheet(isPresented: $showVerification) {
            if let viewModel = vm {
                IngredientVerificationView(
                    ingredients: Binding(
                        get: { viewModel.detectedIngredients },
                        set: { viewModel.detectedIngredients = $0 }
                    ),
                    onFindRecipes: {
                        let ingredients = viewModel.detectedIngredients
                        showVerification = false
                        DispatchQueue.main.async {
                            chatPayload = ChatPayload(entry: .ingredients(ingredients))
                        }
                    },
                    onCancel: { showVerification = false }
                )
            }
        }
        .fullScreenCover(item: $chatPayload) { payload in
            RecipeChatView(
                entry: payload.entry,
                onDismiss: { chatPayload = nil },
                onStartCooking: { preview in
                    // Dismiss the chat cover first, then on the next runloop tick set
                    // `activeSession` so the cooking cover can present cleanly. Two
                    // fullScreenCovers can't co-animate, so this defer is required —
                    // same pattern used for preview→cooking elsewhere in the file.
                    chatPayload = nil
                    DispatchQueue.main.async {
                        activeSession = ActiveSession(
                            recipe: preview.recipe,
                            heroImageData: preview.imageData
                        )
                    }
                }
            )
        }
        .fullScreenCover(item: $activeSession) { session in
            CookingModeView(
                recipe: session.recipe,
                heroImageData: session.heroImageData,
                onClose: { activeSession = nil }
            )
        }
        .sheet(isPresented: $showDinnerPlanning) {
            DinnerPlanningView()
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showSettings) {
            ProfileView()
                .overlay(alignment: .topTrailing) {
                    Button("Done") { showSettings = false }
                        .font(AppFont.text(15, weight: .semibold))
                        .foregroundStyle(AppColor.accent)
                        .padding(.horizontal, AppSpacing.edge)
                        .padding(.top, 18)
                }
        }
        .sheet(isPresented: $showAllRecipes) {
            AllRecipesSheet(
                recipes: allRecipes,
                onSelect: { recipe in
                    // Tap opens the preview first; Start cooking from preview kicks off
                    // the active session.
                    showAllRecipes = false
                    let gradient = RecipeGradient.terracotta
                    DispatchQueue.main.async {
                        previewPayload = RecipePreviewPayload(
                            recipe: RecipeDTO(from: recipe),
                            imageData: recipe.heroImageData,
                            gradient: gradient
                        )
                    }
                },
                onLongPress: { recipe, gradient in
                    previewPayload = RecipePreviewPayload(
                        recipe: RecipeDTO(from: recipe),
                        imageData: recipe.heroImageData,
                        gradient: gradient
                    )
                },
                onDismiss: { showAllRecipes = false }
            )
        }
        .fullScreenCover(item: $previewPayload) { payload in
            // Look up the persisted Recipe model (if any) to drive the favorite state +
            // toggle. The preview can also launch cooking via `activeSession`.
            let model = allRecipes.first { $0.id == payload.recipe.id }
            RecipePreviewView(
                recipe: payload.recipe,
                imageData: payload.imageData,
                gradient: payload.gradient,
                isFavorite: model?.isSaved ?? false,
                onBack: { previewPayload = nil },
                onToggleFavorite: {
                    if let m = model {
                        m.isSaved.toggle()
                        save(context)
                    }
                },
                onStartCooking: {
                    let p = payload
                    previewPayload = nil
                    DispatchQueue.main.async {
                        activeSession = ActiveSession(
                            recipe: p.recipe,
                            heroImageData: p.imageData
                        )
                    }
                },
                activePantryItems: allPantryItems
            )
        }
    }

    // MARK: - Deep-link routing

    /// Route to the active CookingSession, if one exists.
    /// Called from the `cokkery://cooking` deep-link handler (onOpenURL in AppEntry.swift).
    private func openActiveCookingSession() {
        guard activeSession == nil else { return }
        guard let session = activeSessions.first else { return }
        let recipeID = session.recipeID
        let descriptor = FetchDescriptor<Recipe>(
            predicate: #Predicate { $0.id == recipeID }
        )
        guard let model = try? context.fetch(descriptor).first else { return }
        activeSession = ActiveSession(
            recipe: RecipeDTO(from: model),
            heroImageData: model.heroImageData
        )
    }

    // MARK: - Components

    @ViewBuilder
    private var useItUpSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Use it up")
                    .font(AppFont.text(15, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Spacer()
            }
            ForEach(useItUpItems) { item in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(AppFont.text(14, weight: .medium))
                            .foregroundStyle(AppColor.textPrimary)
                        if let label = item.agingLabel {
                            Text(label)
                                .font(AppFont.text(12, weight: .regular))
                                .foregroundStyle(item.agingColor)
                        }
                    }
                    Spacer()
                    Button {
                        suggestWithItem(item)
                    } label: {
                        Text("Suggest")
                            .font(AppFont.text(13, weight: .semibold))
                            .foregroundStyle(AppColor.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .glassEffect(.regular.tint(AppColor.accent.opacity(0.12)), in: Capsule())
                    }
                    .accessibilityLabel("Suggest recipes using \(item.name)")
                }
                .padding(12)
                .background(AppColor.backgroundElevated)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
            }
        }
    }

    private func todaysPlanChip(plan: PlannedDinner) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(AppColor.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Tonight's dinner")
                    .font(AppFont.text(12, weight: .medium))
                    .foregroundStyle(AppColor.textMuted)
                Text(plan.recipeName)
                    .font(AppFont.text(14, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(1)
            }
            Spacer()
            Text("Cook →")
                .font(AppFont.text(13, weight: .semibold))
                .foregroundStyle(AppColor.accent)
        }
        .padding(14)
        .background(AppColor.backgroundElevated)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            // Look up the saved Recipe model by ID for the cook flow.
            if let recipe = allRecipes.first(where: { $0.id == plan.recipeID }) {
                activeSession = ActiveSession(
                    recipe: RecipeDTO(from: recipe),
                    heroImageData: recipe.heroImageData
                )
            } else {
                // Recipe was deleted — use minimal RecipeDTO from plan metadata.
                let dto = RecipeDTO(
                    id: plan.recipeID,
                    name: plan.recipeName,
                    summary: "",
                    totalMinutes: plan.totalMinutes,
                    difficulty: .easy,
                    matchedIngredients: [],
                    missingIngredients: []
                )
                activeSession = ActiveSession(recipe: dto, heroImageData: nil)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tonight's dinner: \(plan.recipeName). Tap to start cooking.")
    }

    private func suggestWithItem(_ item: PantryItem) {
        // Open RecipeChatView directly via ChatPayload — do NOT write to vm.detectedIngredients,
        // which would clobber the camera-scan UserDefaults buffer used by PantryView's
        // "Add from last photo" banner.
        let ingredient = IngredientDTO(name: item.name, confidence: 1.0)
        DispatchQueue.main.async {
            chatPayload = ChatPayload(entry: .ingredients([ingredient]))
        }
    }

    private var analyzeOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.6)
                Text("Reading your ingredients…")
                    .font(AppFont.text(15, weight: .semibold))
                    .foregroundStyle(.white)
                Text("This takes a few seconds.")
                    .font(AppFont.text(13, weight: .regular))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(24)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
        }
        .accessibilityLabel("Reading your ingredients")
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Spacer()
            Button { showDinnerPlanning = true } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "calendar")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular, in: Circle())
                    if dinnerPlanStore.todaysPlan != nil {
                        Circle()
                            .fill(AppColor.accent)
                            .frame(width: 8, height: 8)
                            .offset(x: 4, y: -4)
                    }
                }
            }
            .accessibilityLabel(dinnerPlanStore.todaysPlan != nil
                ? "Plan dinners — dinner planned tonight"
                : "Plan dinners")
            Button { showSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 4)
    }

    private func resumeCard(session: CookingSession) -> some View {
        Button {
            // Look up the persisted Recipe by ID and re-enter cooking mode.
            let recipeID = session.recipeID
            let descriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == recipeID })
            if let model = try? context.fetch(descriptor).first {
                activeSession = ActiveSession(
                    recipe: RecipeDTO(from: model),
                    heroImageData: model.heroImageData
                )
            } else {
                // Recipe was never persisted (e.g. session created in a build before the
                // persist-on-enter fix). Mark the session complete so the orphan card
                // disappears rather than leaving the user with a button that does nothing.
                session.isComplete = true
                session.endedAt = .now
                save(context)
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(AppColor.accentTint).frame(width: 40, height: 40)
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppColor.accentPress)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Resume cooking")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                        .textCase(.uppercase)
                        .kerning(0.8)
                    Text(session.recipeName)
                        .font(AppFont.display(18, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(AppColor.backgroundElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .strokeBorder(AppColor.accent.opacity(0.3), lineWidth: 1.5)
            )
            .appShadow(.card)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Resume cooking \(session.recipeName)")
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Cook")
                .font(AppFont.display(34, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)
                .kerning(-0.8)
            Text("Turn tonight's fridge into dinner.")
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 12)
    }

    private var heroCTA: some View {
        VStack(spacing: 16) {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                showCamera = true
            } label: {
                ZStack {
                    Circle()
                        .fill(AppColor.accent)
                        .frame(width: 160, height: 160)
                    Image(systemName: "camera.fill")
                        .font(.system(size: 56, weight: .regular))
                        .foregroundStyle(.white)
                }
                .shadow(color: AppColor.accent.opacity(0.36), radius: 30, x: 0, y: 10)
                .overlay(Circle().stroke(AppColor.accent.opacity(0.08), lineWidth: 10))
                .scaleEffect(pressedCamera ? AppMotion.pressedScale : 1.0)
                .animation(AppMotion.press, value: pressedCamera)
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in pressedCamera = true }
                    .onEnded { _ in pressedCamera = false }
            )
            .accessibilityLabel("Snap ingredients")
            .accessibilityHint("Opens the camera to photograph your ingredients.")

            VStack(spacing: 2) {
                Text("Snap ingredients")
                    .font(AppFont.display(22, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Cook what you already have — nothing wasted")
                    .font(AppFont.text(13, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
                    .multilineTextAlignment(.center)
            }

            Button {
                chatPayload = ChatPayload(entry: .openEnded)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Chat with the chef")
                        .font(AppFont.text(14, weight: .semibold))
                }
                .foregroundStyle(AppColor.textPrimary)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .glassEffect(.regular, in: Capsule())
                .overlay(Capsule().strokeBorder(AppColor.hairline, lineWidth: 1))
            }
            .accessibilityLabel("Chat with the chef")
            .accessibilityHint("Opens a chat to discuss what you want to cook.")
            .padding(.top, 4)

        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 28)
        .padding(.bottom, 18)
    }

    private var recentCarousel: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recent recipes")
                    .font(AppFont.display(18, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)
                Spacer()
                Button {
                    showAllRecipes = true
                } label: {
                    Text("See all")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.accent)
                }
                .accessibilityLabel("See all recipes")
                .disabled(allRecipes.isEmpty)
            }
            .padding(.horizontal, AppSpacing.edge)
            .padding(.bottom, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(recentRecipes.enumerated()), id: \.element.id) { idx, recipe in
                        Button {
                            // Tap opens the preview so the user can see the recipe first.
                            // Cooking starts only when they tap "Start cooking" on the preview.
                            previewPayload = RecipePreviewPayload(
                                recipe: RecipeDTO(from: recipe),
                                imageData: recipe.heroImageData,
                                gradient: RecipeGradient.forIndex(idx)
                            )
                        } label: {
                            RecentRecipeCard(
                                name: recipe.name,
                                minutes: recipe.totalMinutes,
                                gradient: RecipeGradient.forIndex(idx),
                                imageData: recipe.heroImageData
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AppSpacing.edge)
                .padding(.bottom, 12)
            }
        }
        .padding(.top, 12)
    }
}

#Preview {
    HomeView()
        .environment(AppEnvironment())
        .modelContainer(for: [Recipe.self, CookingStep.self, CookingSession.self], inMemory: true)
}

/// Full list of every persisted recipe — opened from the "See all" button on Home.
/// Lets the user re-cook anything they've previously started or favorited.
private struct AllRecipesSheet: View {
    let recipes: [Recipe]
    let onSelect: (Recipe) -> Void
    let onLongPress: (Recipe, [Color]) -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 12) {
                    HStack {
                        Text("All recipes")
                            .font(AppFont.largeTitle)
                            .foregroundStyle(AppColor.textPrimary)
                            .kerning(-0.8)
                        Spacer()
                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(AppColor.textPrimary)
                                .frame(width: 36, height: 36)
                                .glassEffect(.regular, in: Circle())
                        }
                        .accessibilityLabel("Close")
                    }
                    .padding(.horizontal, AppSpacing.edge)
                    .padding(.top, 8)

                    if recipes.isEmpty {
                        Text("Nothing cooked yet — snap some ingredients to get started.")
                            .font(AppFont.text(14, weight: .regular))
                            .foregroundStyle(AppColor.textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                            .padding(.top, 40)
                    }

                    ForEach(Array(recipes.enumerated()), id: \.element.id) { idx, recipe in
                        CompactRecipeRow(
                            name: recipe.name,
                            subtitle: "\(recipe.totalMinutes) min · \(recipe.difficulty.label)",
                            gradient: RecipeGradient.forIndex(idx),
                            imageData: recipe.heroImageData,
                            trailing: recipe.isSaved ? AnyView(
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(AppColor.accent)
                            ) : nil,
                            onTap: { onSelect(recipe) }
                        )
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.4)
                                .onEnded { _ in
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    onLongPress(recipe, RecipeGradient.forIndex(idx))
                                }
                        )
                    }
                }
                .padding(.horizontal, AppSpacing.edge)
                .padding(.bottom, 40)
                .padding(.top, 12)
            }
        }
    }
}
