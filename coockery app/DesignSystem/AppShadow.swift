import SwiftUI

struct AppShadow {
    let color: Color
    let radius: CGFloat
    let x: CGFloat
    let y: CGFloat

    static let card     = AppShadow(color: Color(hex: "1C1A17").opacity(0.06), radius: 8, x: 0, y: 2)
    static let cardLg   = AppShadow(color: Color(hex: "1C1A17").opacity(0.08), radius: 16, x: 0, y: 4)
    static let drawer   = AppShadow(color: Color(hex: "1C1A17").opacity(0.08), radius: 16, x: 0, y: -4)
    static let pressed  = AppShadow(color: Color(hex: "1C1A17").opacity(0.08), radius: 2, x: 0, y: 1)
    static let accentGlow = AppShadow(color: Color(hex: "D9663F").opacity(0.36), radius: 30, x: 0, y: 10)
}

extension View {
    func appShadow(_ shadow: AppShadow) -> some View {
        self.shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
    }
}
