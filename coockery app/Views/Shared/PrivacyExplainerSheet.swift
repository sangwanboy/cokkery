import SwiftUI

struct PrivacyExplainerSheet: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                Text("How Cokkery uses your data")
                    .font(AppFont.display(22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .padding(.top, 8)

                privacyRow(
                    icon: "lock.fill",
                    title: "Flavor pairing — stays on your phone",
                    body: "Epicure, the ingredient-affinity model, runs entirely on-device. No ingredients or cooking history are sent to a server for pairing."
                )
                privacyRow(
                    icon: "lock.fill",
                    title: "Taste profile — stays on your phone",
                    body: "Your ratings and cook history build a private taste profile via on-device computation. This data never leaves your iPhone."
                )
                privacyRow(
                    icon: "network",
                    title: "Recipe suggestions — uses Vertex AI",
                    body: "Cokkery sends your ingredient list (and optionally your equipment preferences) to Google's Vertex AI to generate recipe suggestions. This is the only data that leaves your device."
                )
            }
            .padding(.horizontal, AppSpacing.edge)
            .padding(.bottom, 40)
        }
        .background(AppColor.background.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func privacyRow(icon: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppColor.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(AppFont.text(15, weight: .semibold)).foregroundStyle(AppColor.textPrimary)
                Text(body).font(AppFont.text(14, weight: .regular)).foregroundStyle(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
