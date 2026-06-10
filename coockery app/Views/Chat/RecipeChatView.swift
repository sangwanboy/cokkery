import SwiftUI
import SwiftData

/// Full-screen conversational recipe discovery. Replaces the one-shot
/// `RecipeSuggestionsView` for both dish-text and photo-ingredients entry paths,
/// and is also the destination of the "Chat with the chef" Home CTA.
///
/// Layout: top bar → scroll of messages (text + cards interleaved) → optional
/// offline banner → input bar at the bottom. The recipe cards inside chat tap
/// into the existing `RecipePreviewView` via `onPreviewRecipe`.
struct RecipeChatView: View {
    enum Entry: Hashable, Identifiable {
        case dish(String)
        case ingredients([IngredientDTO])
        case openEnded

        var id: String {
            switch self {
            case .dish(let s): return "dish:\(s)"
            case .ingredients(let i): return "ingredients:\(i.map(\.name).joined(separator: ","))"
            case .openEnded: return "openEnded"
            }
        }
    }

    let entry: Entry
    let onDismiss: () -> Void
    /// User tapped "Start cooking" on a recipe preview inside the chat. Bubbles up to
    /// HomeView so it can dismiss this chat cover and present the cooking cover.
    let onStartCooking: (RecipePreviewPayload) -> Void

    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var modelContext

    /// SwiftData query for persisted Recipe models — used by the in-chat preview cover
    /// to read favorite state and toggle it on the user's behalf.
    @Query private var allRecipes: [Recipe]
    /// Active (non-depleted) pantry items — threaded into the initial recipe suggestion
    /// call so GeminiClient can include a pantry clause in the system prompt.
    @Query(filter: #Predicate<PantryItem> { !$0.isDepleted })
    private var activePantryItems: [PantryItem]

    @State private var vm: RecipeChatViewModel?
    @State private var inputText: String = ""
    @FocusState private var inputFocused: Bool
    @State private var connectivity = ConnectivityMonitor.shared
    /// Set when the user has captured a photo but hasn't sent the turn yet — rendered
    /// as a thumbnail preview row above the input bar with an X to remove.
    @State private var pendingImageJPEG: Data? = nil
    @State private var showCamera = false
    /// Card tap inside the chat sets this — presents `RecipePreviewView` as a cover
    /// from within the chat. Two `fullScreenCover` modifiers on the same parent stack
    /// reliably; trying to present the preview from HomeView while this chat is itself
    /// a fullScreenCover does not, which was the "tap doesn't open it" symptom.
    @State private var previewPayload: RecipePreviewPayload?

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                if let viewModel = vm {
                    messagesArea(vm: viewModel)
                } else {
                    Spacer()
                }
                if !connectivity.isOnline { offlineBanner }
                if vm?.isReplying == false, vm?.isGeneratingImages == true || vm?.imageGenTimedOut == true {
                    generatingPhotosHint
                }
                if pendingImageJPEG != nil {
                    pendingImagePreview
                }
                inputBar
            }
        }
        .task {
            connectivity.start()
            if vm == nil {
                vm = makeViewModel()
                if case .openEnded = entry {
                    // Auto-focus the input on the open-ended entry — no agent reply is
                    // running so the keyboard is helpful right away.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        inputFocused = true
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraImagePicker { data in
                showCamera = false
                guard let data else { return }
                // Downscale large captures to keep payload size + first-token latency
                // reasonable — same threshold as the in-cooking chat drawer.
                if data.count > 1_200_000, let img = UIImage(data: data),
                   let smaller = img.jpegData(compressionQuality: 0.8) {
                    pendingImageJPEG = smaller
                } else {
                    pendingImageJPEG = data
                }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $previewPayload) { payload in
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
                        save(modelContext)
                    } else {
                        // Recipe wasn't persisted yet — insert as favorited so the heart
                        // sticks across sessions.
                        let new = Recipe(dto: payload.recipe)
                        new.isSaved = true
                        new.heroImageData = payload.imageData
                        modelContext.insert(new)
                        save(modelContext)
                    }
                },
                onStartCooking: {
                    let p = payload
                    previewPayload = nil
                    // Bubble up to HomeView. The parent dismisses this chat cover and
                    // presents the cooking cover with its own deferred-present pattern.
                    onStartCooking(p)
                }
            )
        }
    }

    /// Set of saved recipe IDs built from the @Query result — used to drive `isFavorite`
    /// per card without passing the full array into each RecipeCard.
    private var savedRecipeIDs: Set<UUID> {
        Set(allRecipes.filter { $0.isSaved }.map { $0.id })
    }

    /// Toggle favorite state for a recipe card inside the chat. If the Recipe is already
    /// persisted, toggle its `isSaved`. Otherwise insert it as favorited.
    private func toggleFavorite(display: RecipeDisplay) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let existing = allRecipes.first(where: { $0.id == display.recipe.id }) {
            existing.isSaved.toggle()
        } else {
            let model = Recipe(dto: display.recipe)
            model.isSaved = true
            model.heroImageData = display.imageData
            modelContext.insert(model)
        }
        save(modelContext)
    }

    private func makeViewModel() -> RecipeChatViewModel {
        let viewModel: RecipeChatViewModel
        switch entry {
        case .dish(let name):
            viewModel = RecipeChatViewModel(env: env, modelContext: modelContext, startingFromDish: name)
        case .ingredients(let list):
            viewModel = RecipeChatViewModel(env: env, modelContext: modelContext, startingFromIngredients: list)
        case .openEnded:
            viewModel = RecipeChatViewModel(env: env, modelContext: modelContext)
        }
        // Thread pantry items so the initial suggestion call includes a pantry clause.
        viewModel.pantryItems = activePantryItems
        return viewModel
    }

    // MARK: - Subviews

    private var topBar: some View {
        HStack {
            Button(action: onDismiss) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel("Close chat")
            Spacer()
            VStack(spacing: 2) {
                Text("Chat with the chef")
                    .font(AppFont.text(15, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(subtitle)
                    .font(AppFont.text(11, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
                    .lineLimit(1)
            }
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var subtitle: String {
        switch entry {
        case .dish(let name): return name
        case .ingredients(let list):
            if list.isEmpty { return "Ingredients" }
            return list.prefix(3).map(\.name).joined(separator: ", ")
        case .openEnded: return "What sounds good tonight?"
        }
    }

    /// Sentinel identifier tagged at the bottom of the message stack so we can always
    /// scroll to a known point regardless of which row most recently arrived.
    private static let bottomAnchorID = "recipe-chat-bottom"

    private func messagesArea(vm: RecipeChatViewModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(vm.messages) { message in
                        messageRow(message, vm: vm)
                            .id(message.id)
                    }
                    if vm.isReplying {
                        TypingIndicator()
                            .padding(.leading, AppSpacing.edge)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomAnchorID)
                }
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: vm.messages.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: vm.isReplying) { _, _ in
                scrollToBottom(proxy: proxy)
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        withAnimation(AppMotion.spring) {
            proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
        }
    }

    @ViewBuilder
    private func messageRow(_ message: RecipeChatMessage, vm: RecipeChatViewModel) -> some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 10) {
            if message.isError {
                errorBubble(message, vm: vm)
            } else if !message.text.isEmpty || message.imageJPEG != nil {
                ChatBubble(role: message.role, content: message.text, imageJPEG: message.imageJPEG)
            }

            if !message.recipes.isEmpty {
                VStack(spacing: 10) {
                    ForEach(Array(message.recipes.enumerated()), id: \.element.id) { idx, display in
                        RecipeCard(
                            display: display,
                            gradient: RecipeGradient.forIndex(idx),
                            isBestMatch: idx == 0,
                            isFavorite: savedRecipeIDs.contains(display.recipe.id),
                            isAlmostThere: display.recipe.isAlmostThereWith(pantryItems: activePantryItems),
                            onTap: {
                                previewPayload = RecipePreviewPayload(
                                    recipe: display.recipe,
                                    imageData: display.imageData,
                                    gradient: RecipeGradient.forIndex(idx)
                                )
                            },
                            onToggleFavorite: {
                                toggleFavorite(display: display)
                            },
                            onRetryImage: {
                                RecipeImageService.shared.retry(
                                    for: display,
                                    client: env.apiClient,
                                    context: modelContext
                                )
                            }
                        )
                    }
                }
                .padding(.horizontal, AppSpacing.edge)
            }
        }
        .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
        .padding(.horizontal, message.recipes.isEmpty ? AppSpacing.edge : 0)
    }

    private func errorBubble(_ message: RecipeChatMessage, vm: RecipeChatViewModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColor.error)
                Text("Something went wrong")
                    .font(AppFont.text(13, weight: .semibold))
                    .foregroundStyle(AppColor.error)
            }
            Text(message.text)
                .font(AppFont.text(13, weight: .regular))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                vm.retryLast()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Retry")
                        .font(AppFont.text(13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(AppColor.error))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Retry last message")
        }
        .padding(12)
        .frame(maxWidth: 320, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.bubble, style: .continuous)
                .fill(AppColor.error.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.bubble, style: .continuous)
                .strokeBorder(AppColor.error.opacity(0.3), lineWidth: 1)
        )
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 12, weight: .semibold))
            Text("You're offline. Chat needs a connection.")
                .font(AppFont.text(12, weight: .medium))
        }
        .foregroundStyle(AppColor.warningOnTint)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.warningTint)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous))
        .padding(.horizontal, AppSpacing.edge)
        .padding(.bottom, 6)
    }

    /// Small status hint shown above the input bar while hero images for the latest reply
    /// are still generating, or when the 30s deadline was hit. The send button is disabled
    /// during the generating window — the hint tells the user why.
    private var generatingPhotosHint: some View {
        let timedOut = vm?.imageGenTimedOut == true && vm?.isGeneratingImages == false
        return HStack(spacing: 8) {
            if timedOut {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                Text("Photos still loading — tap \"Retry photo\" on any card.")
                    .font(AppFont.text(12, weight: .medium))
                    .foregroundStyle(AppColor.textMuted)
            } else {
                ProgressView()
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                Text("Loading photos for these recipes…")
                    .font(AppFont.text(12, weight: .medium))
                    .foregroundStyle(AppColor.textMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.bottom, 6)
    }

    private var pendingImagePreview: some View {
        HStack(spacing: 8) {
            if let data = pendingImageJPEG, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Photo attached")
                    .font(AppFont.text(13, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Ask anything about it — ingredients, technique, ripeness…")
                    .font(AppFont.text(11, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Button {
                pendingImageJPEG = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
            }
            .accessibilityLabel("Remove attached photo")
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppColor.paper200)
        )
        .padding(.horizontal, AppSpacing.edge)
        .padding(.bottom, 6)
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask the chef…", text: $inputText, axis: .horizontal)
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(AppColor.textPrimary)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit(submit)
                .textInputAutocapitalization(.sentences)
                .padding(.leading, 16)
                .frame(minHeight: 42)
            Button {
                showCamera = true
            } label: {
                Image(systemName: pendingImageJPEG == nil ? "camera.fill" : "camera.circle.fill")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(pendingImageJPEG == nil ? AppColor.textMuted : AppColor.accent)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel(pendingImageJPEG == nil ? "Attach photo" : "Retake photo")
            Button(action: submit) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(canSend ? AppColor.accent : AppColor.accent.opacity(0.4)))
            }
            .disabled(!canSend)
            .accessibilityLabel("Send")
            .padding(.trailing, 5)
        }
        .glassEffect(.regular, in: Capsule())
        .overlay(Capsule().strokeBorder(AppColor.hairline, lineWidth: 1))
        .padding(.horizontal, AppSpacing.edge)
        .padding(.bottom, 12)
    }

    private var canSend: Bool {
        let hasText = !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasImage = pendingImageJPEG != nil
        // After the 30s timeout `isGeneratingImages` is false, so the send button re-enables.
        let agentBusy = (vm?.isReplying == true) || (vm?.isGeneratingImages == true)
        return (hasText || hasImage) && !agentBusy
    }

    private func submit() {
        let text = inputText
        let image = pendingImageJPEG
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image != nil else { return }
        inputText = ""
        pendingImageJPEG = nil
        vm?.send(text, imageJPEG: image)
    }
}

#Preview {
    RecipeChatView(
        entry: .dish("carbonara"),
        onDismiss: {},
        onStartCooking: { _ in }
    )
    .environment(AppEnvironment())
    .modelContainer(for: [Recipe.self, CookingStep.self, CookingSession.self], inMemory: true)
}
