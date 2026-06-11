import SwiftUI

/// "On-device" trust pill shown when Epicure grounding contributed to a suggestion.
struct OnDeviceBadge: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .semibold))
            Text("On-device")
                .font(AppFont.text(12, weight: .semibold))
        }
        .foregroundStyle(AppColor.accent)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(AppColor.accent.opacity(0.14)), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Personalised on-device by Epicure")
    }
}
