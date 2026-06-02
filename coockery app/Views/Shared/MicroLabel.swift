import SwiftUI

struct MicroLabel: View {
    let text: String
    var foreground: Color = AppColor.textMuted

    var body: some View {
        Text(text)
            .font(AppFont.micro)
            .textCase(.uppercase)
            .kerning(0.9)
            .foregroundStyle(foreground)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 8) {
        MicroLabel(text: "Step 3 of 8")
        MicroLabel(text: "Dish complete", foreground: AppColor.accent)
    }
    .padding()
    .background(AppColor.background)
}
