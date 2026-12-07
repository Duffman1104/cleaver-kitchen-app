#if DEBUG
import Core
import SwiftUI

/// Marketing hero screenshots (DEBUG / `-UITestHeroShot=` only).
/// H1–H2 are visual scaffolds for the sell story until real multi-dish
/// orchestration ships. H3/H6 prefer live Cooking Mode pose layouts.
/// H4/H5 wrap or mimic real import/export surfaces.

enum HeroShotID: String, CaseIterable {
    case h1 = "H1"
    case h2 = "H2"
    case h3 = "H3"
    case h4 = "H4"
    case h5 = "H5"
    case h6 = "H6"

    static func fromLaunchArguments(_ args: [String] = ProcessInfo.processInfo.arguments) -> HeroShotID? {
        guard let raw = args.first(where: { $0.hasPrefix("-UITestHeroShot=") })?
            .split(separator: "=").last.map(String.init) else { return nil }
        return HeroShotID(rawValue: raw)
    }

    var filename: String {
        switch self {
        case .h1: "hero-01-multidish.png"
        case .h2: "hero-02-conflict.png"
        case .h3: "hero-03-laptop-cook.png"
        case .h4: "hero-04-video-import.png"
        case .h5: "hero-05-export.png"
        case .h6: "hero-06-standby-or-outer.png"
        }
    }
}

struct HeroDemoHost: View {
    let shot: HeroShotID
    let recipe: Recipe?

    var body: some View {
        switch shot {
        case .h1: HeroMultiDishView()
        case .h2: HeroConflictView()
        case .h3:
            if let recipe {
                CookingModeView(recipe: recipe)
            } else {
                ContentUnavailableView { Label { Text(verbatim: "Missing seed recipe") } icon: { Image(systemName: "fork.knife") } }
            }
        case .h4: HeroVideoImportPreview()
        case .h5: HeroExportSheetView()
        case .h6: HeroOuterStandByView()
        }
    }
}

// MARK: - H1 Multi-dish timeline

private struct HeroMultiDishView: View {
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: "Tonight · Serve 7:30")
                    .font(.title2.weight(.bold))
                Text(verbatim: "2 dishes · unified timer rail")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack(alignment: .top, spacing: 12) {
                    dishCard(title: "Tuscan Chicken Pasta", color: .orange, steps: ["Sear chicken", "Boil pasta", "Finish sauce"])
                    dishCard(title: "Crispy Herb Potatoes", color: .green, steps: ["Toss oil", "Roast 30 min", "Finish salt"])
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: "Timeline")
                        .font(.headline)
                    timelineRow(time: "6:45", label: "Preheat + start potatoes", color: .green)
                    timelineRow(time: "7:00", label: "Sear chicken", color: .orange)
                    timelineRow(time: "7:10", label: "Pasta water · both active", color: .blue)
                    timelineRow(time: "7:30", label: "Plate & serve", color: .primary)
                }
                .padding()
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))

                HStack(spacing: 12) {
                    timerPill("Pasta · 11:40", .orange)
                    timerPill("Potatoes · 18:20", .green)
                }

                Spacer()
            }
            .padding()
            .navigationTitle(Text(verbatim: "Cook Tonight"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func dishCard(title: String, color: Color, steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 12).fill(color.gradient).frame(height: 90)
                .overlay(Image(systemName: "fork.knife").font(.title).foregroundStyle(.white))
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(2)
            ForEach(steps, id: \.self) { step in
                Text(verbatim: "• \(step)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
    }

    private func timelineRow(time: String, label: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(time).font(.caption.monospacedDigit().weight(.semibold)).frame(width: 44, alignment: .leading)
            Circle().fill(color).frame(width: 10, height: 10).padding(.top, 4)
            Text(label).font(.subheadline)
            Spacer()
        }
    }

    private func timerPill(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(color.opacity(0.18)))
    }
}

// MARK: - H2 Conflict

private struct HeroConflictView: View {
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: "Cooking timeline")
                    .font(.title2.weight(.bold))

                conflictBanner

                VStack(alignment: .leading, spacing: 0) {
                    conflictRow("7:05–7:20", "Hands · sear chicken", "Tuscan Pasta", .orange)
                    Divider()
                    conflictRow("7:10–7:15", "Hands · flip potatoes", "Herb Potatoes", .green)
                    Divider()
                    conflictRow("7:05–7:45", "Oven · 425°F", "Both dishes", .red)
                }
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))

                Text(verbatim: "Cleaver Kitchen flagged overlapping hands + shared oven. Shift potatoes 10 min earlier, or sear chicken after the flip.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button { } label: {
                    Text(verbatim: "Apply suggested fix")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Spacer()
            }
            .padding()
            .navigationTitle(Text(verbatim: "Conflict"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var conflictBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "Hands conflict · 7:10")
                    .font(.headline)
                Text(verbatim: "Two steps need your hands at once, and both want the oven.")
                    .font(.subheadline)
            }
            Spacer()
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.orange.opacity(0.18)))
        .accessibilityIdentifier("hero-conflict-banner")
    }

    private func conflictRow(_ when: String, _ what: String, _ dish: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 4, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(when).font(.caption).foregroundStyle(.secondary)
                Text(what).font(.subheadline.weight(.semibold))
                Text(dish).font(.caption).foregroundStyle(color)
            }
            Spacer()
        }
        .padding(12)
    }
}

// MARK: - H4 Video import preview

private struct HeroVideoImportPreview: View {
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.black.gradient)
                        .frame(height: 180)
                        .overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "play.rectangle.fill").font(.largeTitle).foregroundStyle(.white)
                                Text(verbatim: "instagram.com/reel/…").font(.caption).foregroundStyle(.white.opacity(0.8))
                            }
                        }
                        .listRowInsets(EdgeInsets())
                }
                Section("Title") {
                    TextField("Title", text: .constant("Garlic Butter Shrimp Pasta"))
                }
                Section("Source") {
                    Label { Text(verbatim: "Instagram @cleaverkitchen · video") } icon: { Image(systemName: "video.fill") }
                        .foregroundStyle(.secondary)
                }
                Section {
                    ingredient("12 oz spaghetti", confident: true)
                    ingredient("1 lb shrimp, peeled", confident: true)
                    ingredient("handful of parsley?", confident: false)
                    ingredient("butter (amount unclear)", confident: false)
                } header: {
                    Text(verbatim: "Ingredients (from caption + frames)")
                }
                Section("Steps") {
                    Text(verbatim: "1. Boil pasta until al dente, 9–11 minutes.")
                    Text(verbatim: "2. Sear shrimp in garlic butter, about 2 minutes per side.")
                    Label { Text(verbatim: "Low confidence on butter quantity — edit before saving") } icon: { Image(systemName: "exclamationmark.triangle") }
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .navigationTitle("Review Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {}
                }
            }
        }
    }

    private func ingredient(_ text: String, confident: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text)
            if !confident {
                Label { Text(verbatim: "Couldn't confidently parse this line") } icon: { Image(systemName: "exclamationmark.triangle") }
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - H5 Export sheet

private struct HeroExportSheetView: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack {
                Spacer()
                VStack(spacing: 0) {
                    Text(verbatim: "Export recipe")
                        .font(.headline)
                        .padding(.top, 16)
                        .padding(.bottom, 8)
                    Text(verbatim: "Tuscan Chicken Pasta")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 12)
                    exportRow("Cleaver Kitchen JSON", "Full backup · re-importable", "doc.badge.gearshape")
                    Divider().padding(.leading, 56)
                    exportRow("Markdown", "Notes apps · blogs · GitHub", "text.alignleft")
                    Divider().padding(.leading, 56)
                    exportRow("Paprika (.paprikarecipes)", "Move to Paprika anytime", "shippingbox")
                    Button("Cancel") {}
                        .padding()
                }
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding()
            }
        }
        .navigationBarHidden(true)
    }

    private func exportRow(_ title: String, _ subtitle: String, _ icon: String) -> some View {
        Button {} label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold))
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - H6 Outer / StandBy timer

private struct HeroOuterStandByView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 24) {
                Text(verbatim: "CLEAVER")
                    .font(.caption.weight(.semibold))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.55))
                Text(verbatim: "11:42")
                    .font(.system(size: 96, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(verbatim: "Tuscan Chicken Pasta")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white)
                Text(verbatim: "Step 1 · Boil rigatoni")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                HStack(spacing: 20) {
                    Label { Text(verbatim: "Potatoes 29:18") } icon: { Image(systemName: "timer") }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(.white.opacity(0.12)))
                }
                .foregroundStyle(.white)
            }
            .padding()
        }
        .accessibilityIdentifier("hero-standby")
    }
}
#endif
