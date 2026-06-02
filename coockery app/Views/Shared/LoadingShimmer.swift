import SwiftUI

struct LoadingShimmer: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            LinearGradient(
                colors: [AppColor.paper200, AppColor.paper300, AppColor.paper200],
                startPoint: .leading,
                endPoint: .trailing
            )
            .offset(x: phase * w)
            .frame(width: w)
        }
        .background(AppColor.paper200)
        .clipped()
        .onAppear {
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                phase = 1.5
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    LoadingShimmer()
        .frame(height: 110)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
        .padding()
        .background(AppColor.background)
}
