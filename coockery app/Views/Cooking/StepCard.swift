import SwiftUI

struct StepCard: View {
    let stepNumber: Int
    let label: String?
    let instruction: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("\(stepNumber)")
                    .font(AppFont.text(14, weight: .bold))
                    .foregroundStyle(AppColor.accentPress)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(AppColor.accentTint))
                if let label = label, !label.isEmpty {
                    MicroLabel(text: label)
                }
                Spacer()
            }
            Text(instruction)
                .font(AppFont.display(22, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)
                .kerning(-0.3)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle(padding: 18)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    StepCard(
        stepNumber: 3,
        label: "Sear the chicken",
        instruction: "Place the chicken skin-side down in the hot pan. Don't move it — let a deep golden crust form."
    )
    .padding()
    .background(AppColor.background)
}
