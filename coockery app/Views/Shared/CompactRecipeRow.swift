import SwiftUI

struct CompactRecipeRow: View {
    let name: String
    let subtitle: String
    let trailing: AnyView?
    let gradient: [Color]
    let icon: String
    let imageData: Data?
    let onTap: () -> Void

    init(
        name: String,
        subtitle: String,
        gradient: [Color],
        icon: String = "fork.knife",
        imageData: Data? = nil,
        trailing: AnyView? = nil,
        onTap: @escaping () -> Void = {}
    ) {
        self.name = name
        self.subtitle = subtitle
        self.gradient = gradient
        self.icon = icon
        self.imageData = imageData
        self.trailing = trailing
        self.onTap = onTap
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                ZStack {
                    if let data = imageData, let uiImage = UIImage(data: data) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: icon)
                            .font(.system(size: 24, weight: .regular))
                            .foregroundStyle(AppColor.accent)
                    }
                }
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    Text(name)
                        .font(AppFont.display(20, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(subtitle)
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                    if let trailing = trailing {
                        trailing
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(AppColor.backgroundElevated)
            )
            .appShadow(.card)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack(spacing: 12) {
        CompactRecipeRow(
            name: "Lemon garlic pasta",
            subtitle: "25 min · Easy",
            gradient: RecipeGradient.terracotta,
            trailing: AnyView(MatchPill(text: "8 of 10 matched"))
        )
        CompactRecipeRow(
            name: "Mushroom omelette",
            subtitle: "12 min · Easy",
            gradient: RecipeGradient.warmPaper
        )
    }
    .padding()
    .background(AppColor.background)
}
