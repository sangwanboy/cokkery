import ActivityKit
import SwiftUI
import WidgetKit

/// Lock-Screen + Dynamic-Island + Always-On UI for the cooking timer Live Activity.
///
/// The countdown is driven by `Text(timerInterval:countsDown:)` reading `endDate` directly —
/// the OS animates the digits without the app needing to push one update per second.
struct CookeryLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CookingTimerAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color(.sRGB, red: 0.94, green: 0.91, blue: 0.85, opacity: 1.0))
                .activitySystemActionForegroundColor(Color(.sRGB, red: 0.11, green: 0.10, blue: 0.09, opacity: 1.0))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.recipeName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let step = context.state.stepLabel {
                            Text(step)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.isFinished {
                        Text("Done")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.orange)
                    } else {
                        Text(timerInterval: Date()...context.state.endDate, countsDown: true)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 70)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.isFinished {
                        HStack(spacing: 6) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Time's up — back to the kitchen.")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(.orange)
                    } else {
                        ProgressView(
                            timerInterval: Date()...context.state.endDate,
                            countsDown: true,
                            label: { EmptyView() },
                            currentValueLabel: { EmptyView() }
                        )
                        .tint(.orange)
                    }
                }
            } compactLeading: {
                Image(systemName: "timer")
                    .foregroundStyle(.orange)
            } compactTrailing: {
                if context.state.isFinished {
                    Text("Done").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
                } else {
                    Text(timerInterval: Date()...context.state.endDate, countsDown: true)
                        .monospacedDigit()
                        .frame(width: 44)
                        .multilineTextAlignment(.trailing)
                }
            } minimal: {
                if context.state.isFinished {
                    Image(systemName: "bell.fill").foregroundStyle(.orange)
                } else {
                    Image(systemName: "timer").foregroundStyle(.orange)
                }
            }
        }
    }
}

/// The Lock-Screen rendering of the cooking timer.
private struct LockScreenView: View {
    let context: ActivityViewContext<CookingTimerAttributes>

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                Circle()
                    .strokeBorder(Color.orange.opacity(0.15), lineWidth: 4)
                    .frame(width: 64, height: 64)
                if context.state.isFinished {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.orange)
                } else {
                    ProgressView(
                        timerInterval: Date()...context.state.endDate,
                        countsDown: true,
                        label: { EmptyView() },
                        currentValueLabel: { EmptyView() }
                    )
                    .progressViewStyle(.circular)
                    .tint(.orange)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Cokkery")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.orange)
                    .kerning(0.8)
                Text(context.attributes.recipeName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let step = context.state.stepLabel {
                    Text(step)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if context.state.isFinished {
                Text("Done")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.orange)
            } else {
                Text(timerInterval: Date()...context.state.endDate, countsDown: true)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}
