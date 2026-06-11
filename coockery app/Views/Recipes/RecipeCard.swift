import SwiftUI

struct RecipeCard: View {
    @Bindable var display: RecipeDisplay
    let gradient: [Color]
    var isBestMatch: Bool = false
    var isFavorite: Bool = false
    var isAlmostThere: Bool = false
    var onTap: () -> Void = {}
    var onToggleFavorite: () -> Void = {}
    var onRetryImage: (() -> Void)? = nil

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    imageArea
                        .frame(height: 130)
                        .clipped()
                    HStack {
                        if isBestMatch {
                            Text("BEST MATCH")
                                .font(AppFont.text(10, weight: .bold))
                                .foregroundStyle(AppColor.accentPress)
                                .kerning(0.6)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(AppColor.backgroundElevated.opacity(0.92)))
                        }
                        if isAlmostThere && !isBestMatch {
                            HStack(spacing: 4) {
                                Image(systemName: "cart.badge.plus")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Almost there")
                                    .font(AppFont.text(11, weight: .semibold))
                            }
                            .foregroundStyle(AppColor.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AppColor.accent.opacity(0.10))
                            .clipShape(Capsule())
                            .accessibilityLabel("You have most ingredients for this recipe")
                        }
                        Spacer()
                        favoriteButton
                    }
                    .padding(10)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(display.recipe.name)
                        .font(AppFont.display(18, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 10) {
                        Text("\(display.recipe.totalMinutes) min")
                            .font(AppFont.text(13, weight: .regular))
                            .foregroundStyle(AppColor.textMuted)
                        Text("·")
                            .foregroundStyle(AppColor.textMuted)
                        Text(display.recipe.difficulty.label)
                            .font(AppFont.text(13, weight: .regular))
                            .foregroundStyle(AppColor.textMuted)
                        Spacer()
                        let total = display.recipe.matchedIngredients.count + display.recipe.missingIngredients.count
                        MatchPill(text: "\(display.recipe.matchedIngredients.count) of \(total) matched", tone: .accent)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .background(AppColor.backgroundElevated)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
            .overlay(
                Group {
                    if isBestMatch {
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .strokeBorder(AppColor.accent.opacity(0.35), lineWidth: 1.5)
                    }
                }
            )
            .appShadow(.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(display.recipe.name), \(display.recipe.totalMinutes) minutes, \(display.recipe.difficulty.label)")
        .accessibilityHint(isBestMatch ? "Best match. Double tap to start cooking." : "Double tap to start cooking.")
    }

    private var favoriteButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onToggleFavorite()
        } label: {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isFavorite ? AppColor.accent : .white)
                .frame(width: 32, height: 32)
                .glassEffect(.regular.tint(Color.primary.opacity(0.18)), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
    }

    /// Either the real generated image (faded in), a shimmer placeholder during generation,
    /// a tap-to-retry pill if generation failed, or the gradient fallback.
    @ViewBuilder
    private var imageArea: some View {
        if let data = display.imageData, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .transition(.opacity)
        } else {
            ZStack {
                LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                if display.imageFailed {
                    // Failure state — surface the actual error text underneath the retry pill
                    // so a screenshot is sufficient to diagnose what went wrong.
                    VStack(spacing: 8) {
                        Button {
                            onRetryImage?()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("Retry photo")
                                    .font(AppFont.text(12, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .glassEffect(.regular.tint(Color.primary.opacity(0.22)), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Retry generating photo")

                        if let err = display.lastErrorMessage {
                            Text(err)
                                .font(AppFont.text(10, weight: .regular))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.primary.opacity(0.28)))
                                .padding(.horizontal, 12)
                        }
                    }
                } else {
                    // "Generating photo…" pill — clear in-progress signal.
                    HStack(spacing: 8) {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.white)
                            .scaleEffect(0.7)
                        Text("Generating photo…")
                            .font(AppFont.text(12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassEffect(.regular.tint(Color.primary.opacity(0.20)), in: Capsule())
                }
            }
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        RecipeCard(
            display: RecipeDisplay(recipe: MockRecipes.lemonGarlicPasta),
            gradient: RecipeGradient.terracotta,
            isBestMatch: true
        )
        RecipeCard(
            display: RecipeDisplay(recipe: MockRecipes.mushroomOmelette),
            gradient: RecipeGradient.warmPaper
        )
    }
    .padding()
    .background(AppColor.background)
}
