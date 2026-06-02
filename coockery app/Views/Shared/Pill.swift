import SwiftUI

struct Pill: View {
    let title: String
    var systemIcon: String? = nil
    var isActive: Bool = false
    var action: (() -> Void)? = nil

    var body: some View {
        let label = HStack(spacing: 4) {
            if let icon = systemIcon {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            }
            Text(title).font(AppFont.pillLabel)
        }
            .foregroundStyle(isActive ? AppColor.accentPress : AppColor.textPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(
                Capsule(style: .continuous)
                    .fill(isActive ? AppColor.accentTint : AppColor.backgroundElevated)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isActive ? AppColor.accentBorder : AppColor.hairline, lineWidth: 1)
            )

        if let action = action {
            Button(action: action) { label }
                .buttonStyle(.plain)
        } else {
            label
        }
    }
}

#Preview {
    HStack(spacing: 6) {
        Pill(title: "Substitute?")
        Pill(title: "Why this step?")
        Pill(title: "Help!", isActive: true)
    }
    .padding()
    .background(AppColor.background)
}
