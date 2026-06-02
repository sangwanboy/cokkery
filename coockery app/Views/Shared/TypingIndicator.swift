import SwiftUI

struct TypingIndicator: View {
    @State private var animateIndex: Int = 0
    let timer = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(AppColor.textMuted)
                    .frame(width: 6, height: 6)
                    .opacity(animateIndex == i ? 1.0 : 0.35)
                    .offset(y: animateIndex == i ? -2 : 0)
                    .animation(.easeInOut(duration: 0.3), value: animateIndex)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(AppColor.backgroundElevated)
        .clipShape(
            UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: AppRadius.bubble, bottomLeading: 4, bottomTrailing: AppRadius.bubble, topTrailing: AppRadius.bubble),
                style: .continuous
            )
        )
        .overlay(
            UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: AppRadius.bubble, bottomLeading: 4, bottomTrailing: AppRadius.bubble, topTrailing: AppRadius.bubble),
                style: .continuous
            )
            .strokeBorder(AppColor.hairline, lineWidth: 1)
        )
        .onReceive(timer) { _ in
            animateIndex = (animateIndex + 1) % 3
        }
        .accessibilityLabel("Assistant is typing")
    }
}

#Preview {
    TypingIndicator()
        .padding()
        .background(AppColor.background)
}
