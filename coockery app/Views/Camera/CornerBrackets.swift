import SwiftUI

struct CornerBrackets: View {
    var color: Color = Color.white.opacity(0.55)
    var thickness: CGFloat = 2
    var armLength: CGFloat = 26

    var body: some View {
        GeometryReader { proxy in
            // Frame a square-ish capture window centered horizontally with sensible
            // top/bottom insets that scale with the device — so the brackets always
            // sit between the prompt pill at top and the controls at bottom, no
            // matter what device the user is on.
            let horizontalInset: CGFloat = 32
            let frameWidth = proxy.size.width - horizontalInset * 2
            let topInset: CGFloat = proxy.size.height * 0.18
            let bottomInset: CGFloat = proxy.size.height * 0.34
            let frameHeight = max(0, proxy.size.height - topInset - bottomInset)
            let originX = horizontalInset
            let originY = topInset

            ZStack {
                bracket(rotation: 0)
                    .position(x: originX + armLength / 2,
                              y: originY + armLength / 2)
                bracket(rotation: 90)
                    .position(x: originX + frameWidth - armLength / 2,
                              y: originY + armLength / 2)
                bracket(rotation: 270)
                    .position(x: originX + armLength / 2,
                              y: originY + frameHeight - armLength / 2)
                bracket(rotation: 180)
                    .position(x: originX + frameWidth - armLength / 2,
                              y: originY + frameHeight - armLength / 2)
            }
        }
        .allowsHitTesting(false)
    }

    private func bracket(rotation: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(color).frame(width: armLength, height: thickness)
            Rectangle().fill(color).frame(width: thickness, height: armLength)
        }
        .frame(width: armLength, height: armLength)
        .rotationEffect(.degrees(rotation))
    }
}
