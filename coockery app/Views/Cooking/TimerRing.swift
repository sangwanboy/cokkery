import SwiftUI

struct TimerRing: View {
    let progress: Double
    let remaining: TimeInterval
    let state: TimerService.State

    private var ringColor: Color {
        switch state {
        case .finished: return AppColor.error
        case .paused:   return AppColor.accent.opacity(0.6)
        default:        return AppColor.accent
        }
    }

    private var trackColor: Color {
        state == .finished ? AppColor.errorTint : AppColor.paper300
    }

    private var label: String {
        switch state {
        case .running: return "Auto-started"
        case .paused:  return "Paused"
        case .finished: return "Time's up"
        case .idle: return ""
        }
    }

    private var labelColor: Color {
        switch state {
        case .running: return AppColor.accent
        case .paused:  return AppColor.warning
        case .finished: return AppColor.error
        case .idle: return AppColor.textMuted
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: 10)

            Circle()
                .trim(from: 0, to: max(0.001, CGFloat(progress)))
                .stroke(ringColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: progress)

            VStack(spacing: 6) {
                Text(TimerService.format(remaining))
                    .font(AppFont.display(44, weight: .medium))
                    .foregroundStyle(state == .finished ? AppColor.error : AppColor.textPrimary)
                    .monospacedDigit()
                    .kerning(-1.6)
                    .accessibilityLabel(accessibilityRemainingLabel)

                if !label.isEmpty {
                    HStack(spacing: 5) {
                        Circle().fill(labelColor).frame(width: 6, height: 6)
                        Text(label)
                            .font(AppFont.text(10, weight: .bold))
                            .textCase(.uppercase)
                            .kerning(1.0)
                            .foregroundStyle(AppColor.textMuted)
                    }
                }
            }
        }
        .frame(width: 168, height: 168)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText)
    }

    private var accessibilityRemainingLabel: String {
        let total = Int(ceil(remaining))
        let m = total / 60
        let s = total % 60
        if m > 0 && s > 0 { return "\(m) minutes \(s) seconds remaining" }
        if m > 0 { return "\(m) minutes remaining" }
        return "\(s) seconds remaining"
    }

    private var accessibilityLabelText: String {
        switch state {
        case .finished: return "Timer complete"
        case .paused:   return "Paused, \(accessibilityRemainingLabel)"
        case .running:  return accessibilityRemainingLabel
        case .idle:     return "Timer ready"
        }
    }
}

#Preview {
    VStack(spacing: 32) {
        TimerRing(progress: 0.3, remaining: 192, state: .running)
        TimerRing(progress: 0.5, remaining: 124, state: .paused)
        TimerRing(progress: 1.0, remaining: 0, state: .finished)
    }
    .padding()
    .background(AppColor.background)
}
