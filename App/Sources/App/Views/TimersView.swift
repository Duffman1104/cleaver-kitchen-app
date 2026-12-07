import Core
import SwiftUI

struct TimersView: View {
    @EnvironmentObject private var store: TimerStore
    @State private var manualMinutes = 5
    @State private var timerName = ""
    @FocusState private var nameFocused: Bool

    /// Fix & Polish 3.13: one-tap durations.
    static let presets = [1, 3, 5, 10, 15, 20, 30, 45, 60]

    private var manualLabel: String {
        let name = timerName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? String(localized: "Timer \u{00B7} \(Self.minutesText(manualMinutes))", comment: "Default name for a manual timer, with its length") : name
    }

    static func minutesText(_ minutes: Int) -> String {
        CookPlanStyle.duration(minutes * 60)
    }

    var body: some View {
        List {
            if store.timers.isEmpty {
                ContentUnavailableView(
                    "No Active Timers",
                    systemImage: "timer",
                    description: Text("Timers you start from a recipe step show up here.")
                )
            } else {
                ForEach(store.timers) { timer in
                    TimerRow(timer: timer) {
                        store.remove(timer)
                    }
                }
            }

            Section {
                // Fix & Polish 3.14: optional name so two timers aren't both "Manual timer".
                TextField("Name (optional) \u{2014} e.g. Pasta", text: $timerName)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.sentences)
                    .accessibilityIdentifier("timer-name-field")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.presets, id: \.self) { minutes in
                            Button {
                                manualMinutes = minutes
                            } label: {
                                Text(Self.minutesText(minutes))
                                    .font(.subheadline.weight(manualMinutes == minutes ? .semibold : .regular))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(manualMinutes == minutes ? Color.accentColor.opacity(0.18) : Color(.secondarySystemFill), in: Capsule())
                                    .foregroundStyle(manualMinutes == minutes ? Color.accentColor : .primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(manualMinutes == minutes ? .isSelected : [])
                            .accessibilityIdentifier("timer-preset-\(minutes)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                Stepper(Self.minutesText(manualMinutes), value: $manualMinutes, in: 1...180)
                Button {
                    store.start(label: manualLabel, seconds: manualMinutes * 60, source: .manual)
                    timerName = ""
                    nameFocused = false
                } label: {
                    Label("Start \(Self.minutesText(manualMinutes)) Timer", systemImage: "play.fill")
                }
                .accessibilityIdentifier("timer-start")
            } header: {
                Text("Add a Timer")
            }
        }
        .navigationTitle("Timers")
    }
}

private struct TimerRow: View {
    @ObservedObject var timer: RunningTimer
    @EnvironmentObject private var store: TimerStore
    let onCancel: () -> Void
    @State private var isShowingCancelWarning = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Accessibility text sizes: controls go under the name instead of
        // squeezing it into a one-letter column.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout())
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(timer.label)
                    .font(.headline)
                if let detail = timer.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    Text(formatted(timer.remainingSeconds))
                        .font(.title.weight(.semibold).monospacedDigit())
                        .foregroundStyle(timer.isFinished ? .red : timer.isPaused ? .secondary : .orange)
                    if timer.isFinished {
                        Text("Done")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.red)
                    }
                    if timer.isPaused {
                        Text("Paused")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
            // Fix & Polish 3.15: +1 min and pause/resume.
            HStack(spacing: 10) {
            Button {
                store.addMinute(to: timer)
            } label: {
                Text("+1 min")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemFill), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add one minute to \(timer.label)")
            .accessibilityIdentifier("timer-add-minute")
            if !timer.isFinished {
                Button {
                    store.togglePause(timer)
                } label: {
                    Image(systemName: timer.isPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel(timer.isPaused ? "Resume \(timer.label)" : "Pause \(timer.label)")
                .accessibilityIdentifier("timer-pause-resume")
            }
            Button(role: .destructive) {
                if timer.source == .cookingMode {
                    isShowingCancelWarning = true
                } else {
                    onCancel()
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop \(timer.label)")
            }
        }
        // Cancelling a timer started from a recipe step needs an explicit
        // OK first — it's easy to bump this button by accident while your
        // hands are full of whatever's simmering.
        .alert("Stop This Timer?", isPresented: $isShowingCancelWarning) {
            Button("Cancel", role: .cancel) {}
            Button("OK", role: .destructive) { onCancel() }
        } message: {
            Text("\"\(timer.label)\" was started from Cooking Mode. Stop it?")
        }
    }

    private func formatted(_ seconds: Int) -> String {
        seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
