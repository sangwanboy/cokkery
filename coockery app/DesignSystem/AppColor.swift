import SwiftUI

enum AppColor {
    static let accent           = dynamic(light: Color(hex: "D9663F"), dark: Color(hex: "D9663F"))
    static let accentPress      = dynamic(light: Color(hex: "C45A37"), dark: Color(hex: "C45A37"))
    static let accentTint       = Color(hex: "D9663F").opacity(0.12)
    static let accentBorder     = Color(hex: "D9663F").opacity(0.40)

    static let background       = dynamic(light: Color(hex: "FAF7F2"), dark: Color(hex: "1C1A17"))
    static let backgroundElevated = dynamic(light: Color(hex: "FFFFFF"), dark: Color(hex: "2A2724"))
    static let backgroundSunken = dynamic(light: Color(hex: "F3EDE2"), dark: Color(hex: "161412"))
    static let backgroundPlaceholder = dynamic(light: Color(hex: "EFE7D9"), dark: Color(hex: "2F2C28"))
    static let scrim            = Color(hex: "1C1A17").opacity(0.40)

    static let textPrimary      = dynamic(light: Color(hex: "2A2724"), dark: Color(hex: "F6F1E8"))
    static let textBody         = dynamic(light: Color(hex: "3D3933"), dark: Color(hex: "D7CFC1"))
    static let textMuted        = dynamic(light: Color(hex: "6F665C"), dark: Color(hex: "948A7C"))
    static let textOnAccent     = Color.white

    static let hairline         = dynamic(light: Color(hex: "E8E1D4"), dark: Color(hex: "3A3631"))

    static let success          = Color(hex: "5CB85C")
    static let successTint      = dynamic(light: Color(hex: "E8F3E8"), dark: Color(hex: "1F3A1F"))
    static let successOnTint    = dynamic(light: Color(hex: "2F6B2F"), dark: Color(hex: "B6E5B6"))

    static let warning          = Color(hex: "F0AD4E")
    static let warningTint      = dynamic(light: Color(hex: "FCF1DD"), dark: Color(hex: "3D2E10"))
    static let warningOnTint    = dynamic(light: Color(hex: "8A6020"), dark: Color(hex: "F2D38A"))

    static let error            = Color(hex: "D9534F")
    static let errorTint        = dynamic(light: Color(hex: "F8E3E1"), dark: Color(hex: "3D1B19"))
    static let errorOnTint      = dynamic(light: Color(hex: "8A2A26"), dark: Color(hex: "EFAFAB"))

    static let paper200         = dynamic(light: Color(hex: "F3EDE2"), dark: Color(hex: "2A2724"))
    static let paper300         = dynamic(light: Color(hex: "EFE7D9"), dark: Color(hex: "2F2C28"))
    static let paper400         = dynamic(light: Color(hex: "E8E1D4"), dark: Color(hex: "3A3631"))

    private static func dynamic(light: Color, dark: Color) -> Color {
        Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
}
