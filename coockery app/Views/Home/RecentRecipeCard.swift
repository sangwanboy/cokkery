import SwiftUI

struct RecentRecipeCard: View {
    let name: String
    let minutes: Int
    let gradient: [Color]
    var imageData: Data? = nil

    var body: some View {
        VStack(spacing: 0) {
            thumbnail
                .frame(width: 144, height: 96)
                .clipped()

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(AppFont.display(14, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                Text("\(minutes) min")
                    .font(AppFont.text(11, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(10)
        }
        .frame(width: 144)
        .background(AppColor.backgroundElevated)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
        .appShadow(.card)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(minutes) minutes")
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let data = imageData, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            LinearGradient(
                colors: gradient,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

enum RecipeGradient {
    static let terracotta: [Color] = [Color(hex: "F4D6C5"), Color(hex: "E29874")]
    static let warmPaper:  [Color] = [Color(hex: "EFE7D9"), Color(hex: "D6CCB8")]
    static let greenMiso:  [Color] = [Color(hex: "E8F3E8"), Color(hex: "A8C8A8")]
    static let amberStew:  [Color] = [Color(hex: "FCF1DD"), Color(hex: "E2B97A")]
    static let all: [[Color]] = [terracotta, warmPaper, greenMiso, amberStew]

    static func forIndex(_ i: Int) -> [Color] {
        all[abs(i) % all.count]
    }
}

#Preview {
    HStack {
        RecentRecipeCard(name: "Lemon garlic pasta", minutes: 25, gradient: RecipeGradient.terracotta)
        RecentRecipeCard(name: "Charred broccoli with miso", minutes: 20, gradient: RecipeGradient.greenMiso)
    }
    .padding()
    .background(AppColor.background)
}
