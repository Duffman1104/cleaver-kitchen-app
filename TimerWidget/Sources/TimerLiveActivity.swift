import ActivityKit
import SwiftUI
import WidgetKit

/// Spec §5.5: cooking timers on the lock screen and Dynamic Island, and the
/// primary display for §5.4's "Duo closed (outer 5.4" screen)" pose.
///
/// 2.6.0 (36): bigger, clearer countdown (stops at 0:00 instead of counting
/// back up), what the timer is for, a progress bar, and a "Done" state. The
/// app can't update a Live Activity while it's suspended, so the Activity's
/// stale date is the timer's end: once it passes, `context.isStale` flips
/// and the system re-renders this as "Done" on its own, even when locked.
struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            LockScreenTimerView(attributes: context.attributes, state: context.state,
                                isDone: Self.isDone(context.state, isStale: context.isStale))
        } dynamicIsland: { context in
            let done = Self.isDone(context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: done ? "bell.and.waves.left.and.right.fill" : "timer")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(done ? Color.red : Color.orange)
                        .symbolEffect(.pulse, isActive: done)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if done {
                            Text("Done")
                                .foregroundStyle(.red)
                        } else {
                            TimerClockText(state: context.state)
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.title2.weight(.bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: 110, alignment: .trailing)
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.label)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let detail = context.state.detail {
                            Text(detail)
                                .font(.subheadline)
                                .lineLimit(2)
                        }
                        if !done, context.state.pausedRemainingSeconds == nil {
                            ProgressView(timerInterval: context.state.countdownRange, countsDown: false) {
                                EmptyView()
                            } currentValueLabel: {
                                EmptyView()
                            }
                            .tint(.orange)
                        }
                        HStack {
                            Text(done ? String(localized: "Timer Done") : context.attributes.recipeTitle)
                                .foregroundStyle(done ? Color.red : Color.secondary)
                            if let others = context.state.othersText {
                                Spacer()
                                Text(others)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                if done {
                    Image(systemName: "bell.fill")
                        .foregroundStyle(.red)
                } else {
                    CleaverMarkIcon()
                }
            } compactTrailing: {
                Group {
                    if done {
                        Text("Done")
                            .foregroundStyle(.red)
                    } else {
                        TimerClockText(state: context.state)
                            .foregroundStyle(.orange)
                    }
                }
                .font(.body.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: 58)
            } minimal: {
                if done {
                    Image(systemName: "bell.fill")
                        .foregroundStyle(.red)
                } else {
                    CleaverMarkIcon()
                }
            }
            .keylineTint(done ? .red : .orange)
        }
    }

    /// Done once the app says so, or once a running (not paused) timer's end
    /// — the Activity's stale date — has passed while the app was suspended.
    static func isDone(_ state: TimerActivityAttributes.ContentState, isStale: Bool) -> Bool {
        state.isDone || (isStale && state.pausedRemainingSeconds == nil)
    }
}

/// The compact/minimal Dynamic Island slots are tiny (~20pt) — this crops
/// the app icon to a circle rather than showing it square, since a square
/// image reads as a stray screenshot at that size while a circular badge
/// reads as an app glyph, matching how other apps badge their Live
/// Activities. Deliberately a small (120×120, ~16KB) asset, not the full
/// 1024×1024 App Icon master: Live Activities run under a tight memory
/// budget, and the compact icon silently failed to render at all with the
/// full-size image — confirmed live, no crash, no error, it just never
/// showed up. `CleaverMarkSmall` is a downscaled copy of the same artwork.
private struct CleaverMarkIcon: View {
    var body: some View {
        Image("CleaverMarkSmall")
            .resizable()
            .scaledToFill()
            .frame(width: 20, height: 20)
            .clipShape(Circle())
    }
}

private struct LockScreenTimerView: View {
    let attributes: TimerActivityAttributes
    let state: TimerActivityAttributes.ContentState
    let isDone: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if isDone {
                    Image(systemName: "bell.and.waves.left.and.right.fill")
                        .foregroundStyle(.red)
                    Text("Timer Done")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.red)
                } else {
                    CleaverMarkIcon()
                    Text(attributes.recipeTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let others = state.othersText {
                    Text(others)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.label)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if let detail = state.detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Group {
                    if isDone {
                        Text("Done")
                            .foregroundStyle(.red)
                    } else {
                        TimerClockText(state: state)
                            .foregroundStyle(.orange)
                    }
                }
                .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: 150, alignment: .trailing)
            }
            if !isDone, state.pausedRemainingSeconds == nil {
                ProgressView(timerInterval: state.countdownRange, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(.orange)
            }
        }
        .padding()
        .activityBackgroundTint(Color.black.opacity(0.85))
        .activitySystemActionForegroundColor(.white)
    }
}

/// Counts down live and stops at 0:00, or shows the frozen time (with a
/// pause glyph) while paused.
private struct TimerClockText: View {
    let state: TimerActivityAttributes.ContentState

    var body: some View {
        if let paused = state.pausedRemainingSeconds {
            HStack(spacing: 2) {
                Image(systemName: "pause.fill").font(.caption2)
                Text(verbatim: TimerActivityAttributes.ContentState.clock(paused))
            }
            .monospacedDigit()
        } else {
            Text(timerInterval: state.countdownRange, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}
