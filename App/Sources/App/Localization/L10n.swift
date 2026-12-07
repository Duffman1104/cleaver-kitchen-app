import AVFoundation
import Core
import Foundation
import NaturalLanguage

/// Small helpers for text the app builds at runtime (Siri replies,
/// notifications, share files), so it follows the device language like the
/// SwiftUI views do. Strings live in `App/Resources/Localizable.xcstrings`.
enum L10n {
    /// Spoken text for Cooking Mode. Spanish text (a Spanish recipe, or the
    /// app's own Spanish words) gets a Spanish voice even when the phone's
    /// language is English; anything else keeps the system voice as before.
    static func utterance(_ text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        if NLLanguageRecognizer.dominantLanguage(for: text) == .spanish {
            utterance.voice = AVSpeechSynthesisVoice(language: "es-MX") ?? AVSpeechSynthesisVoice(language: "es-US")
        }
        return utterance
    }

    /// "milk", "milk and eggs", "milk, eggs, and bread" in English;
    /// "leche", "leche y huevos", "leche, huevos y pan" in Spanish.
    static func list(_ items: [String]) -> String {
        ListFormatter.localizedString(byJoining: items)
    }

    /// First letter uppercased, for a sentence that starts with an item name.
    static func capitalizedFirst(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}

extension CookPlanShare {
    /// Localized heading for a shared plan: the sample menu's name, or a
    /// generic one. (Core's `title(dishIDs:)` stays English for its tests.)
    static func localizedTitle(dishIDs: [UUID]) -> String {
        SampleDinner.Menu(planDishIDs: dishIDs)?.localizedTitle
            ?? String(localized: "Cook Together Plan", comment: "Heading of a shared Cook Together timeline")
    }

    /// Localized file name without extension, e.g. "Thanksgiving Dinner – Cook Plan".
    static func localizedFileBaseName(title: String) -> String {
        let cleaned = title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let generic = String(localized: "Cook Together Plan", comment: "Heading of a shared Cook Together timeline")
        if cleaned.isEmpty || cleaned == generic || cleaned == "Cook Together Plan" {
            return String(localized: "Cleaver Cook Plan", comment: "File name of a shared plan with no menu name")
        }
        return String(localized: "\(cleaned) – Cook Plan", comment: "File name of a shared plan: menu name + 'Cook Plan'")
    }

    /// Localized footer printed on every page of a shared plan.
    static var localizedFooterText: String {
        String(localized: "Planned with Cleaver Kitchen · Plan yours free:", comment: "Footer on a shared plan, followed by the App Store link")
    }
}

extension L10n {
    /// Localized version of `TimerSpec.durationLabel(seconds:)`:
    /// "45 sec", "12 min", "1 min 30 sec".
    static func timerDuration(seconds: Int) -> String {
        let seconds = max(0, seconds)
        if seconds < 60 { return String(localized: "\(seconds) sec", comment: "Timer length in seconds") }
        let minutes = seconds / 60, remainder = seconds % 60
        return remainder == 0
            ? String(localized: "\(minutes) min", comment: "Duration in minutes")
            : String(localized: "\(minutes) min \(remainder) sec", comment: "Timer length in minutes and seconds")
    }

    /// Localized version of `TimerSpec.durationLabel` (ranges like "5-7 min").
    static func timerDuration(_ timer: TimerSpec) -> String {
        guard let rangeMax = timer.rangeMaxSeconds else { return timerDuration(seconds: timer.seconds) }
        let low = timer.seconds
        if low < 60, rangeMax < 60 {
            return String(localized: "\(low)-\(rangeMax) sec", comment: "Timer range in seconds")
        }
        if low % 60 == 0, rangeMax % 60 == 0 {
            let lowMinutes = low / 60, highMinutes = rangeMax / 60
            return String(localized: "\(lowMinutes)-\(highMinutes) min", comment: "Timer range in minutes")
        }
        return "\(timerDuration(seconds: low))-\(timerDuration(seconds: rangeMax))"
    }
}

extension ShoppingStores {
    /// Localized "Any store" (Core keeps the English name for its rules).
    static var localizedAnyStoreName: String {
        String(localized: "Any store", comment: "Built-in shopping store: items you can buy anywhere")
    }

    /// Localized `problem(withName:existing:excluding:)`.
    static func localizedProblem(withName raw: String, existing: [ShoppingStore], excluding: UUID? = nil) -> String? {
        guard problem(withName: raw, existing: existing, excluding: excluding) != nil else {
            let name = cleanName(raw).lowercased()
            if !name.isEmpty, name == localizedAnyStoreName.lowercased() {
                let builtIn = localizedAnyStoreName
                return String(localized: "\u{201C}\(builtIn)\u{201D} is built in.")
            }
            return nil
        }
        let name = cleanName(raw)
        if name.isEmpty { return String(localized: "Enter a store name.") }
        if name.lowercased() == anyStoreName.lowercased() {
            let builtIn = localizedAnyStoreName
            return String(localized: "\u{201C}\(builtIn)\u{201D} is built in.")
        }
        return String(localized: "You already have a store called \u{201C}\(name)\u{201D}.")
    }
}

extension LibraryVarietyAdvice {
    /// Localized `message(mains:sides:)` (same rules, Core keeps English).
    static func localizedMessage(mains: Int, sides: Int) -> String? {
        guard message(mains: mains, sides: sides) != nil else { return nil }
        let missing = max(0, targetMains - mains)
        if missing == 0 { return String(localized: "Add a few side dishes so each day gets a side.") }
        return sides < targetSides
            ? String(localized: "Add \(missing) more main dishes and a few sides for more variety.", comment: "Plural on the count")
            : String(localized: "Add \(missing) more main dishes so your week doesn't repeat.", comment: "Plural on the count")
    }
}

extension L10n {
    /// Core's importers write their review notices in English (Core is
    /// tested on Linux and has no string catalog). Known notices are shown
    /// localized; anything else (already-localized app notices) passes through.
    static func reviewNotice(_ notice: String) -> String {
        switch notice {
        case "This doesn't look like a Cleaver Kitchen backup file.":
            String(localized: "This doesn't look like a Cleaver Kitchen backup file.")
        case ImportQualityGate.pageTextNotice:
            String(localized: "This page has no recipe card, so Cleaver read the page text. Check the ingredients and steps before saving.")
        case "Nothing was sorted into ingredients or steps. The post text is in Notes — add the ingredients and steps yourself.":
            String(localized: "Nothing was sorted into ingredients or steps. The post text is in Notes — add the ingredients and steps yourself.")
        case "Found the ingredients but no steps. Add the steps below, or paste the full text with a “Steps” heading.":
            String(localized: "Found the ingredients but no steps. Add the steps below, or paste the full text with a “Steps” heading.")
        case "Found steps but no ingredient list. Add the ingredients below if you need them.":
            String(localized: "Found steps but no ingredient list. Add the ingredients below if you need them.")
        case "No ingredient list or “Steps” heading was found, so these steps were picked out by their cooking verbs. Check them carefully.":
            String(localized: "No ingredient list or “Steps” heading was found, so these steps were picked out by their cooking verbs. Check them carefully.")
        case "Text that wasn’t clearly an ingredient or a step was put in Notes instead of the steps.":
            String(localized: "Text that wasn’t clearly an ingredient or a step was put in Notes instead of the steps.")
        default:
            notice
        }
    }
}

extension L10n {
    /// True when the app is running in Spanish.
    static var isSpanish: Bool { Bundle.main.preferredLocalizations.first == "es" }

    /// A stored (canonical, English) unit as shown in the recipe and on the
    /// shopping list. English shows the stored unit unchanged, exactly as
    /// before; Spanish shows the Spanish abbreviation or word ("cda",
    /// "tazas"). Metric and US abbreviations that read the same (g, ml, oz,
    /// lb…) are left alone. Scaling and conversion still use the stored unit.
    static func displayUnit(_ unit: String, quantity: Double?) -> String {
        guard isSpanish else { return unit }
        let plural = (quantity ?? 1) > 1
        switch unit {
        case "cup": return plural ? String(localized: "cups", comment: "Unit, plural") : String(localized: "cup", comment: "Unit, singular")
        case "tbsp": return String(localized: "tbsp", comment: "Unit abbreviation: tablespoon")
        case "tsp": return String(localized: "tsp", comment: "Unit abbreviation: teaspoon")
        case "pinch": return plural ? String(localized: "pinches", comment: "Unit, plural") : String(localized: "pinch", comment: "Unit, singular")
        case "dash": return plural ? String(localized: "dashes", comment: "Unit, plural") : String(localized: "dash", comment: "Unit, singular")
        case "clove": return plural ? String(localized: "cloves", comment: "Unit, plural: garlic cloves") : String(localized: "clove", comment: "Unit, singular: garlic clove")
        case "can": return plural ? String(localized: "cans", comment: "Unit, plural") : String(localized: "can", comment: "Unit, singular")
        case "jar": return plural ? String(localized: "jars", comment: "Unit, plural") : String(localized: "jar", comment: "Unit, singular")
        case "package": return plural ? String(localized: "packages", comment: "Unit, plural") : String(localized: "package", comment: "Unit, singular")
        case "stick": return plural ? String(localized: "sticks", comment: "Unit, plural: sticks of butter") : String(localized: "stick", comment: "Unit, singular: stick of butter")
        case "slice": return plural ? String(localized: "slices", comment: "Unit, plural") : String(localized: "slice", comment: "Unit, singular")
        case "piece": return plural ? String(localized: "pieces", comment: "Unit, plural") : String(localized: "piece", comment: "Unit, singular")
        case "bunch": return plural ? String(localized: "bunches", comment: "Unit, plural") : String(localized: "bunch", comment: "Unit, singular")
        case "head": return plural ? String(localized: "heads", comment: "Unit, plural: heads of lettuce") : String(localized: "head", comment: "Unit, singular: head of lettuce")
        case "sprig": return plural ? String(localized: "sprigs", comment: "Unit, plural") : String(localized: "sprig", comment: "Unit, singular")
        case "stalk": return plural ? String(localized: "stalks", comment: "Unit, plural: celery stalks") : String(localized: "stalk", comment: "Unit, singular: celery stalk")
        default: return unit
        }
    }
}

extension PhotoLineRole {
    /// Localized tag name in Photo import's Tag Lines view.
    var localizedLabel: String {
        switch self {
        case .title: String(localized: "Title", comment: "Photo import line tag")
        case .ingredient: String(localized: "Ingredient", comment: "Photo import line tag")
        case .step: String(localized: "New Step", comment: "Photo import line tag")
        case .continuation: String(localized: "Joins Line Above", comment: "Photo import line tag")
        case .note: String(localized: "Note", comment: "Photo import line tag")
        case .meta: String(localized: "Servings / Time", comment: "Photo import line tag")
        case .ignore: String(localized: "Ignore", comment: "Photo import line tag")
        }
    }
}

extension Recipe {
    /// `cookPlanDish()` with the planner's two built-in English phrases in the
    /// app's language: the name of a recipe without a title, and the single
    /// "Make <dish>" step used for a recipe without steps.
    func localizedCookPlanDish() -> CookPlanDishInput {
        var dish = cookPlanDish()
        let englishName = dish.name
        if dish.name == CookPlanDishBuilder.untitledDishName {
            dish.name = String(localized: "Untitled recipe", comment: "Cook Together: name of a recipe with no title")
        }
        if dish.steps.count == 1, dish.steps[0].text == "Make \(englishName)" {
            let name = dish.name
            dish.steps[0].text = String(localized: "Make \(name)", comment: "Cook Together: the one step of a recipe that has no steps")
        }
        return dish
    }
}

extension RecipeShareText.Labels {
    /// Device-language labels for a shared recipe. Core's default `.english`
    /// stays English so its unit tests don't depend on the locale.
    static var localized: Self {
        .init(
            servings: { (count: Int) in String(localized: "\(count) servings") },
            prep: { (minutes: Int) in String(localized: "\(minutes) min prep") },
            cook: { (minutes: Int) in String(localized: "\(minutes) min cook") },
            ingredientsHeading: String(localized: "Ingredients"),
            stepsHeading: String(localized: "Steps"),
            sourceLabel: String(localized: "Source"),
            footer: String(localized: "Shared from Cleaver Kitchen", comment: "Footer on a shared recipe, followed by the App Store link"),
            untitled: String(localized: "Untitled recipe")
        )
    }
}
