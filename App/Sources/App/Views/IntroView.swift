import Core
import SwiftUI
import UIKit

/// Three-screen first-launch intro, shown once and only while the Library is
/// empty (and re-openable from Settings > "How Cleaver Kitchen works").
/// Skippable from every screen; Skip and finishing do the same thing.
/// Static layout: no network, no permission prompts, no paywall. Every claim
/// is a real feature.
struct IntroView: View {
    /// CK-12: grows with the Text Size setting instead of a fixed point size.
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 76
    let onFinish: () -> Void
    /// `nil` when re-opened from Settings (no sample buttons there).
    let onTrySampleDinner: (() -> Void)?
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let titles: [LocalizedStringKey] = [
        "Cook more than one dish",
        "One timeline, one serve time",
        "Follow it step by step",
    ]
    private let texts: [LocalizedStringKey] = [
        "Pick your dishes and the time you want to eat. Cleaver Kitchen builds one timeline.",
        "Cleaver Kitchen works backward from your serve time. Step times are estimates.",
        "Move through steps by tapping, or turn on Voice Control in Settings and hold the mic to say \u{201C}next\u{201D}, \u{201C}back\u{201D} or \u{201C}timer\u{201D}. Timers are built into Cooking Mode.",
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip", action: onFinish)
                    .font(.body.weight(.medium))
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .accessibilityIdentifier("intro-skip")
            }

            TabView(selection: $page) {
                ForEach(0..<3, id: \.self) { index in
                    GeometryReader { proxy in
                        ScrollView {
                            VStack(spacing: 20) {
                                Spacer(minLength: 0)
                                visual(for: index)
                                    .accessibilityHidden(index != 2)
                                Text(titles[index])
                                    .font(.title.bold())
                                    .multilineTextAlignment(.center)
                                Text(texts[index])
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)
                                Spacer(minLength: 0)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                        }
                    }
                    .tag(index)
                    .accessibilityIdentifier("intro-page-\(index + 1)")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            VStack(spacing: 8) {
                if page == 2, let onTrySampleDinner {
                    Button(action: onTrySampleDinner) {
                        Text("Try it with a sample dinner")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("intro-try-sample")
                    Button("Start with my own recipes", action: onFinish)
                        .font(.body.weight(.medium))
                        .padding(.vertical, 6)
                        .accessibilityIdentifier("intro-own-recipes")
                } else {
                    Button {
                        if page < 2 {
                            if reduceMotion { page += 1 } else { withAnimation { page += 1 } }
                        } else {
                            onFinish()
                        }
                    } label: {
                        Text(page < 2 ? "Next" : "Done")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("intro-next")
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Color(.systemBackground))
        .interactiveDismissDisabled()
    }

    // MARK: - Visuals

    @ViewBuilder
    private func visual(for index: Int) -> some View {
        switch index {
        case 0:
            HStack(spacing: 12) {
                ForEach(SampleDinner.dishes, id: \.key) { dish in
                    dishCard(dish)
                }
            }
            .padding(.horizontal, 24)
        case 1:
            miniTimeline
                .padding(.horizontal, 24)
        default:
            Image(systemName: "timer")
                .font(.system(size: iconSize))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.accentColor)
        }
    }

    private func dishCard(_ dish: SampleDinner.Dish) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let image = Self.photo(for: SampleDinner.photoResourceName(for: dish)) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color.accentColor.opacity(0.15)
                }
            }
            .frame(height: 96)
            .frame(maxWidth: .infinity)
            .clipped()
            ExpandableTitleText(title: dish.title, lineLimit: 3, font: .footnote.weight(.semibold))
                .padding(.horizontal, 10)
            Text(dish.course.localizedLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    /// Read-only illustration made from the two sample dishes (serve 7:30 PM).
    private var miniTimeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("EXAMPLE \u{2022} SERVE AT 7:30 PM")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 10)
            timelineRow("7:00 PM", "Potatoes go in the oven", "Roast 30 min")
            timelineRow("7:18 PM", "Salmon joins the oven", "Roast 12 min")
            timelineRow("7:30 PM", "Plate and serve", "Your serve time")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func timelineRow(_ time: LocalizedStringKey, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(time)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.accentColor)
                .frame(width: 66, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    private static func photo(for key: String) -> UIImage? {
        guard let url = Bundle.main.url(forResource: key, withExtension: "jpg"),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}
