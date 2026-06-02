import SwiftUI

struct ConfettiView: View {
    let particleCount: Int = 26
    @State private var startTime = Date()

    private let colors: [Color] = [
        Color(hex: "D9663F"),
        Color(hex: "F0AD4E"),
        Color(hex: "5CB85C"),
        Color(hex: "E29874"),
        Color(hex: "F4D6C5")
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { context in
            Canvas { ctx, size in
                let now = context.date.timeIntervalSince(startTime)
                let progress = min(1.0, now / 1.6)
                for i in 0..<particleCount {
                    let seed = Double(i)
                    let xRel = (seed * 37).truncatingRemainder(dividingBy: 100) / 100.0
                    let xJitter = sin(seed * 1.6) * 20
                    let x = xRel * size.width + xJitter
                    let topStart = (seed * 53).truncatingRemainder(dividingBy: 60) / 100.0
                    let bottomFinal = (size.height * 0.55) + sin(seed * 0.9) * 60
                    let y = (topStart * size.height) + bottomFinal * progress
                    let w: CGFloat = 6 + CGFloat((i % 4)) * 1.5
                    let h: CGFloat = 10 + CGFloat((i % 3)) * 1.5
                    let rotation = Angle.degrees(Double(i * 47).truncatingRemainder(dividingBy: 360) + progress * 180)
                    let opacity: Double = 0.85 * (1.0 - max(0, progress - 0.8) * 5)
                    let color = colors[i % colors.count].opacity(opacity)
                    let rect = CGRect(x: x - w/2, y: y - h/2, width: w, height: h)

                    ctx.translateBy(x: rect.midX, y: rect.midY)
                    ctx.rotate(by: rotation)
                    ctx.translateBy(x: -rect.midX, y: -rect.midY)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                    ctx.translateBy(x: rect.midX, y: rect.midY)
                    ctx.rotate(by: -rotation)
                    ctx.translateBy(x: -rect.midX, y: -rect.midY)
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear { startTime = Date() }
        .accessibilityHidden(true)
    }
}

#Preview {
    ZStack {
        AppColor.background.ignoresSafeArea()
        ConfettiView()
    }
}
