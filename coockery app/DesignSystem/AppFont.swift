import SwiftUI

enum AppFont {
    enum DisplayWeight {
        case regular, medium, bold
        var postScript: String {
            switch self {
            case .regular: return "Fraunces72pt-Regular"
            case .medium:  return "Fraunces72pt-SemiBold"
            case .bold:    return "Fraunces72pt-Bold"
            }
        }
    }

    enum TextWeight {
        case regular, medium, semibold, bold
        var postScript: String {
            switch self {
            case .regular:  return "Inter-Regular"
            case .medium:   return "Inter-Medium"
            case .semibold: return "Inter-SemiBold"
            case .bold:     return "Inter-Bold"
            }
        }
    }

    // Sizes scale with Dynamic Type when the closest system text style is supplied via `relativeTo:`.
    private static func relative(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case 0..<14:  return .caption
        case 14..<16: return .footnote
        case 16..<17: return .callout
        case 17..<19: return .body
        case 19..<21: return .title3
        case 21..<24: return .title2
        case 24..<30: return .title
        default:      return .largeTitle
        }
    }

    static func display(_ size: CGFloat, weight: DisplayWeight = .medium) -> Font {
        Font.custom(weight.postScript, size: size, relativeTo: relative(for: size))
    }

    static func text(_ size: CGFloat, weight: TextWeight = .regular) -> Font {
        Font.custom(weight.postScript, size: size, relativeTo: relative(for: size))
    }

    static let largeTitle = display(34, weight: .bold)
    static let title1     = display(28, weight: .bold)
    static let title2     = display(22, weight: .medium)
    static let title3     = display(20, weight: .medium)

    static let headline   = text(17, weight: .semibold)
    static let body       = text(17, weight: .regular)
    static let callout    = text(16, weight: .regular)
    static let subheadline = text(15, weight: .regular)
    static let footnote   = text(13, weight: .regular)
    static let caption1   = text(12, weight: .regular)
    static let caption2   = text(11, weight: .regular)
    static let micro      = text(11, weight: .bold)

    static let buttonLabel = text(17, weight: .semibold)
    static let pillLabel   = text(13, weight: .semibold)
}

extension Text {
    func micro() -> some View {
        self.font(AppFont.micro)
            .textCase(.uppercase)
            .kerning(0.9)
            .foregroundStyle(AppColor.textMuted)
    }
}
