import AppIntents
import Core
import SwiftData

/// "Hey Siri, what's for dinner in Cleaver" — a pure query, answered by
/// voice/dialog without opening the app at all, unlike `StartCookingIntent`.
/// Reads the same `SharedModelContainer` the widget does.
struct WhatsForDinnerIntent: AppIntent {
    static let title: LocalizedStringResource = "What's for Dinner"
    static let description = IntentDescription("Tells you what's planned to eat today in Cleaver Kitchen.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = ModelContext(SharedModelContainer.shared)
        let today = Calendar.current.startOfDay(for: Date())
        let days = (try? context.fetch(FetchDescriptor<MealPlanDay>())) ?? []

        guard let day = days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: today) }), !day.items.isEmpty else {
            return .result(dialog: "Nothing's planned for today yet.")
        }

        let recipes = (try? context.fetch(FetchDescriptor<Recipe>())) ?? []
        let recipeTitles = Dictionary(recipes.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let titles = day.items.compactMap { CustomMealPlan.displayTitle(for: $0, recipeTitles: recipeTitles) }

        guard !titles.isEmpty else {
            return .result(dialog: "Nothing's planned for today yet.")
        }

        let dishes = L10n.list(titles)
        return .result(dialog: "Today you're having \(dishes).")
    }
}
