import Core
import SwiftUI

/// Colors and formatting shared by the Cook Together screens.
enum CookPlanStyle {
    private static let palette: [Color] = [.orange, .blue, .green, .purple, .pink, .teal, .indigo, .red, .brown, .mint]

    static func color(forDishAt index: Int) -> Color {
        palette[((index % palette.count) + palette.count) % palette.count]
    }

    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "9:05 PM the day before" / "Mon 9:05 PM" when `date` isn't on the serve day.
    static func dayClock(_ date: Date, serve: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: serve) { return clock(date) }
        if let dayBefore = cal.date(byAdding: .day, value: -1, to: serve), cal.isDate(date, inSameDayAs: dayBefore) {
            let time = clock(date)
            return String(localized: "\(time) the day before", comment: "Cook Together: a step on the day before the serve day")
        }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    static func duration(_ seconds: Int) -> String {
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes < 1 { return String(localized: "<1 min", comment: "Duration under one minute") }
        if minutes < 60 { return String(localized: "\(minutes) min", comment: "Duration in minutes") }
        let hours = minutes / 60, mins = minutes % 60
        return mins == 0
            ? String(localized: "\(hours) hr", comment: "Duration in whole hours")
            : String(localized: "\(hours) hr \(mins) min", comment: "Duration in hours and minutes")
    }

    /// "Plus overnight chill (make ahead)" / "Plus 4 hr marinate (make ahead)".
    static func makeAheadNote(_ summary: CookPlanMakeAhead.Summary) -> String {
        let activity: String = switch summary.activity {
        case .marinate: String(localized: "marinate", comment: "Make-ahead activity, as in 'plus 4 hr marinate (make ahead)'")
        case .rise: String(localized: "rise", comment: "Make-ahead activity: dough rising, as in 'plus 2 hr rise (make ahead)'")
        case .freeze: String(localized: "freeze", comment: "Make-ahead activity, as in 'plus overnight freeze (make ahead)'")
        case .soak: String(localized: "soak", comment: "Make-ahead activity, as in 'plus overnight soak (make ahead)'")
        case .chill: String(localized: "chill", comment: "Make-ahead activity: in the fridge, as in 'plus overnight chill (make ahead)'")
        case .rest: String(localized: "rest", comment: "Make-ahead activity, as in 'plus 2 hr rest (make ahead)'")
        }
        if summary.isOvernight {
            return String(localized: "Plus overnight \(activity) (make ahead)", comment: "Cook Together note; the activity is like 'chill'")
        }
        let length = duration(summary.seconds)
        return String(localized: "Plus \(length) \(activity) (make ahead)", comment: "Cook Together note: length like '4 hr', then the activity like 'marinate'")
    }

    static func countdown(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

/// Small "Active" / "Passive" capsule.
struct CookKindBadge: View {
    let kind: CookStepKind

    var body: some View {
        Label(kind.localizedLabel, systemImage: kind == .active ? "hand.raised.fill" : "hourglass")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background((kind == .active ? Color.red : Color.secondary).opacity(0.15), in: Capsule())
            .foregroundStyle(kind == .active ? Color.red : Color.secondary)
            .accessibilityLabel(kind == .active ? "Active, hands-on" : "Passive, hands-free")
    }
}

/// One timeline row: clock time on the left, a colored bar for the dish, then
/// dish name, step text, duration, and active/passive.
struct CookPlanRow: View {
    let item: CookPlanItem
    var state: CookPlanRowState?
    var showDishName = true
    /// When set, rows on another day than serving show the weekday.
    var serveTime: Date? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .trailing, spacing: 2) {
                if let serveTime, !Calendar.current.isDate(item.start, inSameDayAs: serveTime) {
                    Text(item.start.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.indigo)
                }
                Text(CookPlanStyle.clock(item.start))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Text(CookPlanStyle.duration(item.durationSeconds))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 74, alignment: .trailing)

            RoundedRectangle(cornerRadius: 2)
                .fill(CookPlanStyle.color(forDishAt: item.dishIndex))
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if showDishName {
                        ExpandableTitleText(
                            title: item.dishName,
                            lineLimit: 1,
                            font: .caption.weight(.bold)
                        )
                        .foregroundStyle(CookPlanStyle.color(forDishAt: item.dishIndex))
                    }
                    Text("Step \(item.stepIndex + 1)/\(item.stepCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if item.timer != nil {
                        Image(systemName: "timer").font(.caption).foregroundStyle(.secondary)
                            .accessibilityLabel("Has a timer")
                    }
                }
                Text(item.stepText)
                    .font(.subheadline)
                    .strikethrough(state == .done)
                HStack(spacing: 6) {
                    CookKindBadge(kind: item.kind)
                    if item.isMakeAhead {
                        Label("Make ahead", systemImage: "moon.zzz")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.indigo.opacity(0.15), in: Capsule())
                            .foregroundStyle(.indigo)
                            .accessibilityIdentifier("make-ahead-badge")
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .opacity(state == .done ? 0.45 : 1)
        .background(alignment: .leading) {
            if state == .current {
                RoundedRectangle(cornerRadius: 10)
                    .fill(CookPlanStyle.color(forDishAt: item.dishIndex).opacity(0.14))
                    .padding(.horizontal, -8)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
