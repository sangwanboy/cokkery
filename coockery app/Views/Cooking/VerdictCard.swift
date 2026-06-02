import SwiftUI

struct VerdictCard: View {
    let result: DonenessResult

    private var tone: Tone {
        switch result {
        case .done: return .done
        case .needsMoreTime: return .wait
        case .overcooked: return .over
        case .uncertain: return .uncertain
        }
    }

    enum Tone {
        case done, wait, over, uncertain
        var background: Color {
            switch self {
            case .done: return AppColor.successTint
            case .wait: return AppColor.warningTint
            case .over: return AppColor.errorTint
            case .uncertain: return AppColor.paper200
            }
        }
        var iconColor: Color {
            switch self {
            case .done: return AppColor.success
            case .wait: return AppColor.warning
            case .over: return AppColor.error
            case .uncertain: return AppColor.textMuted
            }
        }
        var iconName: String {
            switch self {
            case .done: return "checkmark"
            case .wait: return "clock.badge.exclamationmark"
            case .over: return "exclamationmark.triangle.fill"
            case .uncertain: return "questionmark"
            }
        }
        var title: String {
            switch self {
            case .done: return "Looks perfect."
            case .wait: return "Needs a bit longer."
            case .over: return "Looks overcooked — let's adjust."
            case .uncertain: return "Hard to tell from this angle."
            }
        }
    }

    private var subtitle: String {
        switch result {
        case .done(let advice): return advice ?? "Move to the next step."
        case .needsMoreTime(_, let advice): return advice
        case .overcooked(let advice): return advice
        case .uncertain(let advice): return advice
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().fill(tone.iconColor).frame(width: 40, height: 40)
                    Image(systemName: tone.iconName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(tone.title)
                        .font(AppFont.display(19, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(subtitle)
                        .font(AppFont.text(14, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(AppColor.backgroundElevated)
        )
        .appShadow(.cardLg)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack(spacing: 12) {
        VerdictCard(result: .done(advice: "That golden crust is exactly what we're after."))
        VerdictCard(result: .needsMoreTime(seconds: 180, advice: "I'll extend the timer — keep an eye on the edges."))
        VerdictCard(result: .overcooked(advice: "Pull from heat, finish with a splash of stock."))
    }
    .padding()
    .background(AppColor.background)
}
