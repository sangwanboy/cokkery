import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// True if the timer is over from the widget's perspective — either the app pushed
/// `isFinished = true` via `LiveActivityService.finish(...)`, OR the system has marked
/// the activity stale because wall-clock time passed the `staleDate` we set to match
/// `endDate`. The latter is the only signal we get when the app was backgrounded /
/// killed at the moment the timer expired (TimerService.tick() is foreground-only).
private func isDone(_ context: ActivityViewContext<CookingTimerAttributes>) -> Bool {
    context.state.isFinished || context.isStale
}

/// Lock-Screen + Dynamic-Island UI for the cooking timer Live Activity.
///
/// The countdown is driven by `Text(timerInterval:countsDown:)` reading `endDate` directly —
/// the OS animates the digits without the app needing to push one update per second.
///
/// **Background tint:** intentionally NOT set via `.activityBackgroundTint(...)` so iOS
/// picks a system-native background that adapts to wallpaper + light/dark mode. The
/// previous warm cream tint washed out the orange "Resume" button (bordered orange on
/// peach = low contrast). Letting the OS pick mirrors how Apple's own Live Activities
/// (Maps, Timer, Music) look on the Lock Screen.
struct CookryLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CookingTimerAttributes.self) { context in
            LockScreenView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(Color.orange.opacity(0.18))
                                .frame(width: 36, height: 36)
                            Image(systemName: isDone(context) ? "bell.fill" : "flame.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.orange)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(context.attributes.recipeName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if context.state.isPaused {
                                Text("Paused")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.orange)
                                    .lineLimit(1)
                            } else if let step = context.state.stepLabel {
                                Text(step)
                                    .font(.system(size: 11, weight: .regular))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.leading, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if isDone(context) {
                        Text("Done")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(.orange)
                            .padding(.trailing, 2)
                    } else if let frozen = context.state.pausedRemaining {
                        Text(formatMSS(frozen))
                            .frame(minWidth: 78, alignment: .trailing)
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary.opacity(0.55))
                            .padding(.trailing, 2)
                    } else {
                        Text(timerInterval: Date()...context.state.endDate, countsDown: true)
                            .multilineTextAlignment(.trailing)
                            .frame(minWidth: 78, alignment: .trailing)
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .padding(.trailing, 2)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if isDone(context) {
                        Link(destination: URL(string: "cokkery://cooking")!) {
                            HStack(spacing: 8) {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                Text(context.state.requiresPhotoCheck
                                     ? "Time to check doneness 📷"
                                     : "Time's up — back to the kitchen.")
                                    .font(.system(size: 14, weight: .medium))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .opacity(0.5)
                            }
                            .foregroundStyle(.orange)
                            .padding(.top, 4)
                        }
                    } else {
                        VStack(spacing: 10) {
                            if let frozen = context.state.pausedRemaining {
                                // Static progress bar showing the frozen-at-pause progress.
                                let total = max(1, context.attributes.totalSeconds)
                                let progress = max(0, min(1, (Double(total) - frozen) / Double(total)))
                                ProgressView(value: progress)
                                    .tint(.orange)
                                    .opacity(0.6)
                            } else {
                                ProgressView(
                                    timerInterval: Date()...context.state.endDate,
                                    countsDown: true,
                                    label: { EmptyView() },
                                    currentValueLabel: { EmptyView() }
                                )
                                .tint(.orange)
                            }

                            HStack(spacing: 10) {
                                Button(intent: ToggleCookingTimerIntent()) {
                                    Label(
                                        context.state.isPaused ? "Resume" : "Pause",
                                        systemImage: context.state.isPaused ? "play.fill" : "pause.fill"
                                    )
                                        .font(.system(size: 14, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                                .tint(.orange)
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)

                                Button(intent: OpenDonenessCheckIntent()) {
                                    Label("Check in", systemImage: "camera.viewfinder")
                                        .font(.system(size: 14, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                                .tint(.orange)
                                .buttonStyle(.borderedProminent)
                                .buttonBorderShape(.capsule)
                            }
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: compactIconName(for: context.state))
                    .foregroundStyle(.orange)
            } compactTrailing: {
                if isDone(context) {
                    Text("Done")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.orange)
                } else if let frozen = context.state.pausedRemaining {
                    Text(formatMSS(frozen))
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.orange.opacity(0.7))
                } else {
                    Text(timerInterval: Date()...context.state.endDate, countsDown: true)
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }
            } minimal: {
                Image(systemName: compactIconName(for: context.state))
                    .foregroundStyle(.orange)
            }
            .widgetURL(URL(string: "cokkery://cooking")!)
        }
    }

    private func compactIconName(for state: CookingTimerAttributes.ContentState) -> String {
        if state.isFinished { return "bell.fill" }
        if state.isPaused { return "pause.fill" }
        return "flame.fill"
    }
}

/// The Lock-Screen rendering of the cooking timer.
private struct LockScreenView: View {
    let context: ActivityViewContext<CookingTimerAttributes>

    // Total vertical budget: iOS limits the Lock-Screen activity card to ~160-180pt.
    // Tighter 2-row layout to come in under that ceiling so nothing is clipped:
    //   Row 1: ring + (brand/step inline above title) + countdown   (~62pt incl. spacing)
    //   Row 2: Pause/Resume + Check in pills                         (~36pt)
    //   Padding 12 + 12 = 24                                         total ~122pt
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                TimelineView(.animation) { tl in
                    nativeProgressRing(now: tl.date)
                }
                .frame(width: 50, height: 50)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.orange)
                        Text("COKKERY")
                            .font(.system(size: 10, weight: .heavy))
                            .kerning(0.7)
                            .foregroundStyle(.orange)
                        if let step = context.state.stepLabel {
                            Text("·")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.primary.opacity(0.45))
                            Text(step.uppercased())
                                .font(.system(size: 10, weight: .heavy))
                                .kerning(0.4)
                                .foregroundStyle(.primary.opacity(0.7))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    Text(context.attributes.recipeName)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if isDone(context) {
                    Text("Done")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else if let frozen = context.state.pausedRemaining {
                    Text(formatMSS(frozen))
                        .frame(width: 84, alignment: .trailing)
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.55))
                        .lineLimit(1)
                } else {
                    Text(timerInterval: Date()...context.state.endDate, countsDown: true)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 84, alignment: .trailing)
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            }

            if !isDone(context) {
                HStack(spacing: 8) {
                    Button(intent: ToggleCookingTimerIntent()) {
                        Label(
                            context.state.isPaused ? "Resume" : "Pause",
                            systemImage: context.state.isPaused ? "play.fill" : "pause.fill"
                        )
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                    }
                    .tint(.orange)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)

                    Button(intent: OpenDonenessCheckIntent()) {
                        Label("Check in", systemImage: "camera.viewfinder")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                    }
                    .tint(.orange)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .widgetURL(URL(string: "cokkery://cooking")!)
    }

    /// Apple-native `Gauge` rendering for the cooking progress. `.accessoryCircularCapacity`
    /// draws a filled circular gauge — the system handles stroke, fill, animation, and
    /// rendering optimizations, so we avoid the flicker that a hand-rolled
    /// `Circle().trim(from: 0, to:)` with periodic timeline updates produces.
    @ViewBuilder
    private func nativeProgressRing(now: Date) -> some View {
        let total = max(1, context.attributes.totalSeconds)
        let remaining: TimeInterval = {
            if let frozen = context.state.pausedRemaining { return frozen }
            return max(0, context.state.endDate.timeIntervalSince(now))
        }()
        let elapsed = Double(total) - remaining
        let progress = max(0, min(1, elapsed / Double(total)))
        ZStack {
            Gauge(value: progress) { EmptyView() }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(.orange)
                .opacity(context.state.isPaused ? 0.65 : 1.0)
            if isDone(context) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.orange)
            }
        }
    }
}

private func formatMSS(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(ceil(seconds)))
    let m = total / 60
    let s = total % 60
    return String(format: "%d:%02d", m, s)
}

private extension CookingTimerAttributes {
    static var preview: CookingTimerAttributes {
        CookingTimerAttributes(recipeName: "Quick Chilli Maggie", totalSeconds: 180)
    }
}

private extension CookingTimerAttributes.ContentState {
    static var running: CookingTimerAttributes.ContentState {
        .init(endDate: Date().addingTimeInterval(154), isFinished: false, stepLabel: "Boil water")
    }
    static var almostDone: CookingTimerAttributes.ContentState {
        .init(endDate: Date().addingTimeInterval(18), isFinished: false, stepLabel: "Simmer")
    }
    static var finished: CookingTimerAttributes.ContentState {
        .init(endDate: Date(), isFinished: true, stepLabel: "Plate up")
    }
    static var donenessFinish: CookingTimerAttributes.ContentState {
        .init(endDate: Date(), isFinished: true, stepLabel: "Sear chicken", requiresPhotoCheck: true)
    }
}

#Preview("Lock Screen", as: .content, using: CookingTimerAttributes.preview) {
    CookryLiveActivity()
} contentStates: {
    CookingTimerAttributes.ContentState.running
    CookingTimerAttributes.ContentState.almostDone
    CookingTimerAttributes.ContentState.finished
    CookingTimerAttributes.ContentState.donenessFinish
}

#Preview("Dynamic Island expanded", as: .dynamicIsland(.expanded), using: CookingTimerAttributes.preview) {
    CookryLiveActivity()
} contentStates: {
    CookingTimerAttributes.ContentState.running
    CookingTimerAttributes.ContentState.finished
    CookingTimerAttributes.ContentState.donenessFinish
}

#Preview("Dynamic Island compact", as: .dynamicIsland(.compact), using: CookingTimerAttributes.preview) {
    CookryLiveActivity()
} contentStates: {
    CookingTimerAttributes.ContentState.running
    CookingTimerAttributes.ContentState.finished
}
