import Core
import SwiftData
import SwiftUI
import WidgetKit

/// Home Screen widget: shows the active cooking timer when there is one
/// (it's time-sensitive — someone glancing at their Home Screen wants to
/// know how much longer, same info as the Dynamic Island Live Activity but
/// available without a timer actively running the Live Activity's own
/// display), falling back to today's meal plan otherwise. One widget that
/// does both rather than two separate ones — matches how a person actually
/// uses it: check the timer while cooking, check the meal plan any other
/// time.
struct MealPlanWidgetEntry: TimelineEntry {
    let date: Date
    let activeTimer: SharedActiveTimer?
    let todaysMeals: [(course: String, title: String)]
}

struct MealPlanWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> MealPlanWidgetEntry {
        MealPlanWidgetEntry(date: Date(), activeTimer: nil, todaysMeals: [(
            course: RecipeCourse.main.localizedLabel,
            title: String(localized: "Roast Chicken", comment: "Example dish in the widget placeholder")
        )])
    }

    func getSnapshot(in context: Context, completion: @escaping (MealPlanWidgetEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MealPlanWidgetEntry>) -> Void) {
        let entry = currentEntry()
        // Refresh right when the active timer ends (so the widget flips
        // back to the meal plan promptly instead of showing a dead
        // countdown), or in an hour if nothing's running — `TimerStore`
        // already forces an immediate reload on every start/stop, this is
        // just the fallback for whenever that doesn't fire.
        let nextRefresh = entry.activeTimer?.endDate ?? Date().addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func currentEntry() -> MealPlanWidgetEntry {
        MealPlanWidgetEntry(date: Date(), activeTimer: SharedTimerStorage.read(), todaysMeals: Self.fetchTodaysMeals())
    }

    private static func fetchTodaysMeals() -> [(course: String, title: String)] {
        let context = ModelContext(SharedModelContainer.shared)
        let today = Calendar.current.startOfDay(for: Date())
        guard let days = try? context.fetch(FetchDescriptor<MealPlanDay>()),
              let todayPlan = days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: today) }),
              !todayPlan.items.isEmpty,
              let recipes = try? context.fetch(FetchDescriptor<Recipe>())
        else { return [] }

        let titles = Dictionary(recipes.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        return todayPlan.items.compactMap { item in
            guard let title = CustomMealPlan.displayTitle(for: item, recipeTitles: titles) else { return nil }
            return (course: item.course.localizedLabel, title: title)
        }
    }
}

struct MealPlanWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MealPlanWidgetEntry

    var body: some View {
        Group {
            if let activeTimer = entry.activeTimer {
                timerView(activeTimer)
            } else {
                mealPlanView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }

    /// A widget with nothing but "Timer" / "Today's Plan" on it doesn't say
    /// which app is doing the reminding — same small (120×120) asset as
    /// the Dynamic Island's compact icon, for the same reason: an app icon
    /// reads instantly, a generic SF Symbol doesn't.
    @ViewBuilder
    private func brandRow(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Image("CleaverMarkSmall")
                .resizable()
                .scaledToFill()
                .frame(width: 14, height: 14)
                .clipShape(Circle())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func timerView(_ timer: SharedActiveTimer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            brandRow("Cleaver Kitchen Timer")
            Text(timer.label)
                .font(.headline)
                .lineLimit(2)
            Text(timer.endDate, style: .timer)
                .font(.title2.monospacedDigit().bold())
                .foregroundStyle(.orange)
            if family != .systemSmall {
                Text(timer.recipeTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var mealPlanView: some View {
        VStack(alignment: .leading, spacing: 4) {
            brandRow("Today's Plan")
            if entry.todaysMeals.isEmpty {
                Text("Nothing planned yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                let visibleCount = family == .systemSmall ? 2 : 4
                ForEach(Array(entry.todaysMeals.prefix(visibleCount).enumerated()), id: \.offset) { _, meal in
                    Text(meal.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
            }
        }
    }
}

struct MealPlanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.mealPlan, provider: MealPlanWidgetProvider()) { entry in
            MealPlanWidgetView(entry: entry)
        }
        .configurationDisplayName("Cleaver Kitchen")
        .description("Shows your active timer, or today's meal plan.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#Preview(as: .systemSmall) {
    MealPlanWidget()
} timeline: {
    MealPlanWidgetEntry(date: Date(), activeTimer: SharedActiveTimer(label: "Simmer sauce", recipeTitle: "Weeknight Pasta", endDate: Date().addingTimeInterval(600)), todaysMeals: [])
    MealPlanWidgetEntry(date: Date(), activeTimer: nil, todaysMeals: [(course: "Main", title: "Roast Chicken"), (course: "Side", title: "Garlic Bread")])
}
