import SwiftUI

struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    var systemIcon: String?
    var trailingText: String?
    var isDisabled: Bool
    @State private var pressed = false

    init(
        _ title: String,
        systemIcon: String? = nil,
        trailingText: String? = nil,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemIcon = systemIcon
        self.trailingText = trailingText
        self.isDisabled = isDisabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.sm) {
                if let icon = systemIcon {
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                }
                Text(title)
                    .font(AppFont.buttonLabel)
                    .kerning(-0.2)
                if let trailingText = trailingText {
                    Text(trailingText)
                        .font(.system(size: 18, weight: .semibold))
                }
            }
            .foregroundStyle(AppColor.textOnAccent)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.cta, style: .continuous)
                    .fill(pressed ? AppColor.accentPress : AppColor.accent)
            )
            .opacity(isDisabled ? 0.4 : 1)
            .scaleEffect(pressed ? AppMotion.pressedScale : 1.0)
            .appShadow(pressed ? .pressed : .card)
            .animation(AppMotion.press, value: pressed)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !isDisabled { pressed = true } }
                .onEnded { _ in pressed = false }
        )
        .accessibilityLabel(Text(title))
    }
}

#Preview {
    VStack(spacing: 12) {
        PrimaryButton("Start cooking", action: {})
        PrimaryButton("Done with this step", trailingText: "→", action: {})
        PrimaryButton("Disabled state", isDisabled: true, action: {})
    }
    .padding()
    .background(AppColor.background)
}
