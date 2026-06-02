import SwiftUI

struct SecondaryButton: View {
    let title: String
    let action: () -> Void
    var systemIcon: String? = nil
    @State private var pressed = false

    init(_ title: String, systemIcon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemIcon = systemIcon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = systemIcon {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                }
                Text(title).font(AppFont.text(15, weight: .semibold))
            }
            .foregroundStyle(AppColor.textPrimary)
            .padding(.horizontal, 18)
            .frame(minHeight: AppSpacing.tapTarget)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous)
                    .fill(AppColor.backgroundElevated)
            )
            .scaleEffect(pressed ? AppMotion.pressedScale : 1.0)
            .appShadow(pressed ? .pressed : .card)
            .animation(AppMotion.press, value: pressed)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
        .accessibilityLabel(Text(title))
    }
}

#Preview {
    HStack(spacing: 12) {
        SecondaryButton("Retake", action: {})
        SecondaryButton("Use this photo", systemIcon: "checkmark", action: {})
    }
    .padding()
    .background(AppColor.background)
}
