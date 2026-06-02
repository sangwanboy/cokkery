import SwiftUI

struct CardStyle: ViewModifier {
    var padding: CGFloat = 14
    var radius: CGFloat = AppRadius.card
    var background: Color = AppColor.backgroundElevated

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(background)
            )
            .appShadow(.card)
    }
}

extension View {
    func cardStyle(padding: CGFloat = 14, radius: CGFloat = AppRadius.card, background: Color = AppColor.backgroundElevated) -> some View {
        modifier(CardStyle(padding: padding, radius: radius, background: background))
    }
}

#Preview {
    VStack(alignment: .leading) {
        Text("Step 3 of 8").micro()
        Text("Sear the chicken")
            .font(AppFont.title2)
            .foregroundStyle(AppColor.textPrimary)
    }
    .cardStyle(padding: 18)
    .padding()
    .background(AppColor.background)
}
