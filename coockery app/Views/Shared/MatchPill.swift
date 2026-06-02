import SwiftUI

struct MatchPill: View {
    let text: String
    var tone: Tone = .accent

    enum Tone {
        case accent, green, amber, red, neutral

        var background: Color {
            switch self {
            case .accent:  return AppColor.accentTint
            case .green:   return AppColor.successTint
            case .amber:   return AppColor.warningTint
            case .red:     return AppColor.errorTint
            case .neutral: return AppColor.paper200
            }
        }
        var foreground: Color {
            switch self {
            case .accent:  return AppColor.accentPress
            case .green:   return AppColor.successOnTint
            case .amber:   return AppColor.warningOnTint
            case .red:     return AppColor.errorOnTint
            case .neutral: return AppColor.textPrimary
            }
        }
    }

    var body: some View {
        Text(text)
            .font(AppFont.text(11, weight: .semibold))
            .foregroundStyle(tone.foreground)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule(style: .continuous).fill(tone.background))
    }
}

#Preview {
    VStack(spacing: 8) {
        MatchPill(text: "8 of 10 matched")
        MatchPill(text: "Step done", tone: .green)
        MatchPill(text: "Auto-extended +3:00", tone: .amber)
        MatchPill(text: "Overcooked", tone: .red)
        MatchPill(text: "Vegetarian", tone: .neutral)
    }
    .padding()
    .background(AppColor.background)
}
