import SwiftUI

enum AppMotion {
    static let spring        = Animation.interactiveSpring(response: 0.4, dampingFraction: 0.8)
    static let springPunch   = Animation.spring(response: 0.32, dampingFraction: 0.6)
    static let press         = Animation.easeOut(duration: 0.12)

    static let pressedScale: CGFloat = 0.98
    static let punchStart: CGFloat = 0.92
}
