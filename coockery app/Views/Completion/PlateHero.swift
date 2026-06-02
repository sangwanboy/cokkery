import SwiftUI

struct PlateHero: View {
    var size: CGFloat = 240

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: "F4D6C5"), Color(hex: "E29874"), Color(hex: "B85838")],
                        center: UnitPoint(x: 0.4, y: 0.35),
                        startRadius: 0,
                        endRadius: size
                    )
                )
                .shadow(color: Color(hex: "B85838").opacity(0.3), radius: 30, y: 20)
                .overlay(
                    Circle()
                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
                )

            Image(systemName: "fork.knife")
                .font(.system(size: 80, weight: .light))
                .foregroundStyle(Color(hex: "7B3923"))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

#Preview {
    PlateHero()
        .padding()
        .background(AppColor.background)
}
