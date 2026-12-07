import Core
import SwiftUI

/// 2.6.0 (36): running timers used to get lost — once a step's timer chip
/// was tapped, Cooking Mode showed nothing (the Timers tab badge sits under
/// the full-screen cover), and a finished timer only turned its row red on
/// a tab you might not be looking at. These are the always-visible pieces:
///
/// - `ActiveTimersBar`: big countdowns pinned to the top of Cooking Mode.
/// - `FloatingTimerPill`: the featured timer above the tab bar everywhere else.
/// - `TimerDoneOverlay`: a full-screen "Timer Done" card saying what
///   finished (timer, step, recipe) with +1 min / Stop, while the in-app
///   alarm rings (`TimerAlarmPlayer`).

enum TimerClock {
    static func text(_ seconds: Int) -> String {
        TimerActivityAttributes.ContentState.clock(seconds)
    }
}

extension TimerStore {
    /// Finished first (newest first), then running by soonest end, then paused.
    var activeTimersForDisplay: [RunningTimer] { activeTimersForDisplay(prioritizing: nil) }

    /// Same, but in Cooking Mode the recipe on screen's own timers come
    /// before other recipes' (after any finished ones), so a timer you just
    /// started for this step is never the one tucked under "+N more".
    func activeTimersForDisplay(prioritizing recipeTitle: String?) -> [RunningTimer] {
        activeTimers.sorted { a, b in
            if a.isFinished != b.isFinished { return a.isFinished }
            if a.isFinished { return a.endDate > b.endDate }
            if let recipeTitle {
                let aHere = a.recipeTitle == recipeTitle, bHere = b.recipeTitle == recipeTitle
                if aHere != bHere { return aHere }
            }
            if a.isPaused != b.isPaused { return !a.isPaused }
            if a.isPaused { return (a.pausedRemaining ?? 0) < (b.pausedRemaining ?? 0) }
            return a.endDate < b.endDate
        }
    }
}

// MARK: - Cooking Mode bar

/// Rows, not a horizontal ScrollView: a ScrollView at the top of the
/// navigation stack extends under the navigation bar and pads its content
/// by the bar's height, which left an empty band (or clipped cards) above
/// the step. Rows also keep every timer readable without swiping. Up to
/// `collapsedCount` show; "+N more" expands the rest.
struct ActiveTimersBar: View {
    @ObservedObject var store: TimerStore
    /// The recipe in Cooking Mode; its timers list first.
    var recipeTitle: String?
    @State private var isExpanded = false
    private let collapsedCount = 2

    var body: some View {
        let timers = store.activeTimersForDisplay(prioritizing: recipeTitle)
        if !timers.isEmpty {
            let shown = isExpanded ? timers : Array(timers.prefix(collapsedCount))
            VStack(spacing: 6) {
                ForEach(shown) { timer in
                    ActiveTimerRow(timer: timer, store: store)
                }
                if timers.count > collapsedCount {
                    Button {
                        withAnimation { isExpanded.toggle() }
                    } label: {
                        Label(isExpanded ? String(localized: "Show Fewer") : String(localized: "+\(timers.count - collapsedCount) more"),
                              systemImage: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("cooking-active-timers-more")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("cooking-active-timers")
        }
    }
}

private struct ActiveTimerRow: View {
    @ObservedObject var timer: RunningTimer
    let store: TimerStore
    @State private var isShowingCancelWarning = false

    private var tint: Color {
        timer.isFinished ? .red : timer.isPaused ? .secondary : .orange
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: timer.isFinished ? "bell.fill" : timer.isPaused ? "pause.fill" : "timer")
                .font(.headline)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(timer.label)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if timer.isFinished {
                    Text("Done")
                } else {
                    Text(verbatim: TimerClock.text(timer.remainingSeconds))
                }
            }
            .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
            .foregroundStyle(tint)
            .lineLimit(1)
            .layoutPriority(1)
            HStack(spacing: 8) {
                if timer.isFinished {
                    Button {
                        store.addMinute(to: timer)
                    } label: {
                        Text("+1 min")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(.secondarySystemFill), in: Capsule())
                    }
                    .accessibilityLabel("Add one minute to \(timer.label)")
                } else {
                    Button {
                        store.togglePause(timer)
                    } label: {
                        Image(systemName: timer.isPaused ? "play.circle.fill" : "pause.circle.fill")
                            .font(.title)
                            .foregroundStyle(Color.accentColor)
                    }
                    .accessibilityLabel(timer.isPaused ? "Resume \(timer.label)" : "Pause \(timer.label)")
                }
                Button {
                    if timer.source == .cookingMode, !timer.isFinished {
                        isShowingCancelWarning = true
                    } else {
                        store.remove(timer)
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Stop \(timer.label)")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.opacity(timer.isFinished ? 0.8 : 0.3), lineWidth: timer.isFinished ? 2 : 1)
        )
        .accessibilityIdentifier("cooking-active-timer")
        .alert("Stop This Timer?", isPresented: $isShowingCancelWarning) {
            Button("Cancel", role: .cancel) {}
            Button("OK", role: .destructive) { store.remove(timer) }
        } message: {
            Text("\"\(timer.label)\" was started from Cooking Mode. Stop it?")
        }
    }
}

// MARK: - Floating pill (main app screens)

struct FloatingTimerPill: View {
    @ObservedObject var store: TimerStore
    let onTap: () -> Void

    var body: some View {
        if let featured = store.featuredTimer {
            Button(action: onTap) {
                FloatingTimerPillLabel(timer: featured.timer, othersCount: featured.othersCount)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the Timers tab")
            .accessibilityIdentifier("floating-timer-pill")
        }
    }
}

private struct FloatingTimerPillLabel: View {
    @ObservedObject var timer: RunningTimer
    let othersCount: Int

    var body: some View {
        let clock = TimerClock.text(timer.remainingSeconds)
        HStack(spacing: 10) {
            Image(systemName: timer.isFinished ? "bell.fill" : timer.isPaused ? "pause.fill" : "timer")
                .font(.headline)
            Text(timer.label)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: 4)
            Group {
                if timer.isFinished {
                    Text("Done")
                } else {
                    Text(verbatim: clock)
                }
            }
            .font(.title3.weight(.bold).monospacedDigit())
            if othersCount > 0 {
                Text("+\(othersCount) more")
                    .font(.caption.weight(.semibold))
                    .opacity(0.85)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 380)
        .background(timer.isFinished ? Color.red : Color.orange, in: Capsule())
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Done card

/// Pass the store explicitly: this sits outside (above) the views that
/// get `TimerStore` from `.environmentObject`.
struct TimerDoneOverlay: ViewModifier {
    @ObservedObject var store: TimerStore

    func body(content: Content) -> some View {
        let finished = store.finishedTimers
        content
            .overlay {
                if !finished.isEmpty {
                    ZStack {
                        Color.black.opacity(0.45)
                            .ignoresSafeArea()
                        TimerDoneCard(timers: finished, store: store)
                            .padding(24)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: finished.map(\.id))
    }
}

extension View {
    func timerDoneOverlay(_ store: TimerStore) -> some View {
        modifier(TimerDoneOverlay(store: store))
    }
}

private struct TimerDoneCard: View {
    let timers: [RunningTimer]
    let store: TimerStore

    var body: some View {
        if let newest = timers.first {
            VStack(spacing: 14) {
                Image(systemName: "bell.and.waves.left.and.right.fill")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(.red)
                    .symbolEffect(.pulse, options: .repeating)
                    .accessibilityHidden(true)
                Text("Timer Done")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(.red)
                VStack(spacing: 6) {
                    Text(newest.label)
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)
                    if let detail = newest.detail {
                        Text(detail)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if let contextTitle = newest.contextTitle {
                        Text(contextTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("timer-done-label")

                if timers.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(timers.dropFirst()) { other in
                            Label(other.label, systemImage: "bell.fill")
                                .font(.subheadline)
                                .foregroundStyle(.red)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 12) {
                    Button {
                        store.addMinute(to: newest)
                    } label: {
                        Text("+1 min")
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Add one minute to \(newest.label)")
                    .accessibilityIdentifier("timer-done-add-minute")

                    Button {
                        store.remove(newest)
                    } label: {
                        Text("Stop")
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .accessibilityLabel("Stop \(newest.label)")
                    .accessibilityIdentifier("timer-done-stop")
                }
                .controlSize(.large)
                .font(.headline)

                if timers.count > 1 {
                    Button("Stop All") { store.removeFinished() }
                        .font(.subheadline.weight(.semibold))
                        .tint(.red)
                        .accessibilityIdentifier("timer-done-stop-all")
                }
            }
            .padding(24)
            .frame(maxWidth: 420)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("timer-done-card")
        }
    }
}
