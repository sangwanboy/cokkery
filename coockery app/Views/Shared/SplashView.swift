import SwiftUI

/// Brief launch animation shown on cold launch.
/// Renders the Cookery wordmark + the pan-circle mark, animates them in, then calls `onFinish`.
/// Total runtime ~1.8s. Tap-to-skip is supported.
struct SplashView: View {
    let onFinish: () -> Void

    @State private var iconScale: CGFloat = 0.6
    @State private var iconOpacity: Double = 0
    @State private var wordmarkOpacity: Double = 0
    @State private var wordmarkOffset: CGFloat = 12
    @State private var dotPulse: CGFloat = 0.85

    private let totalDuration: TimeInterval = 1.8

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            // Subtle terracotta glow behind the mark
            RadialGradient(
                colors: [AppColor.accent.opacity(0.18), AppColor.accent.opacity(0)],
                center: .center, startRadius: 0, endRadius: 280
            )
            .ignoresSafeArea()
            .opacity(iconOpacity)

            VStack(spacing: 24) {
                Spacer()

                // Pan mark — circle with handle + 3 ingredient dots
                ZStack {
                    Circle()
                        .stroke(AppColor.accent, lineWidth: 6)
                        .frame(width: 96, height: 96)
                    // Handle
                    Capsule()
                        .fill(AppColor.accent)
                        .frame(width: 38, height: 8)
                        .offset(x: 64)
                    // Ingredient dots — gentle scale pulse
                    Circle().fill(AppColor.accent).frame(width: 14, height: 14)
                        .offset(x: -8, y: -10).scaleEffect(dotPulse)
                    Circle().fill(AppColor.accent).frame(width: 11, height: 11)
                        .offset(x: 10, y: 6).scaleEffect(dotPulse)
                    Circle().fill(AppColor.accent).frame(width: 9, height: 9)
                        .offset(x: -2, y: 18).scaleEffect(dotPulse)
                }
                .scaleEffect(iconScale)
                .opacity(iconOpacity)

                Text("Cookery")
                    .font(AppFont.display(40, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .kerning(-1)
                    .opacity(wordmarkOpacity)
                    .offset(y: wordmarkOffset)

                Spacer()

                Text("Your sous-chef")
                    .font(AppFont.text(13, weight: .semibold))
                    .textCase(.uppercase)
                    .kerning(0.8)
                    .foregroundStyle(AppColor.textMuted)
                    .opacity(wordmarkOpacity * 0.7)
                    .padding(.bottom, 48)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onFinish()
        }
        .accessibilityLabel("Cookery")
        .onAppear { animateIn() }
    }

    private func animateIn() {
        withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
            iconScale = 1.0
            iconOpacity = 1
        }
        withAnimation(.easeOut(duration: 0.5).delay(0.25)) {
            wordmarkOpacity = 1
            wordmarkOffset = 0
        }
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true).delay(0.5)) {
            dotPulse = 1.1
        }
        // Auto-advance after the splash plays.
        DispatchQueue.main.asyncAfter(deadline: .now() + totalDuration) {
            onFinish()
        }
    }
}

#Preview {
    SplashView(onFinish: {})
}
