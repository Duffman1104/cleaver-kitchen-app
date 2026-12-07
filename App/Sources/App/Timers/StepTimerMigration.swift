import Core
import Foundation
import SwiftData

/// CK-01: once per `StepTimerRefresh.currentVersion`, re-run the timer
/// extractor over every saved step so recipes imported before the fix lose
/// their wrong timers ("1.5 hours" → 5 hours). Only steps whose timers
/// actually change are written.
@MainActor
enum StepTimerMigration {
    private static let versionKey = "stepTimerExtractorVersion"

    static func runIfNeeded(container: ModelContainer, defaults: UserDefaults = .standard) {
        guard defaults.integer(forKey: versionKey) < StepTimerRefresh.currentVersion else { return }
        let context = container.mainContext
        guard let steps = try? context.fetch(FetchDescriptor<Step>()) else { return }
        let extractor = TimerExtractor()
        var changed = 0
        // Samples are built from our own text and timers; a Spanish sample's
        // timers come from the English lines (L10N-ES), so re-reading its
        // Spanish text would drop them.
        for step in steps where step.recipe?.isSampleRecipe != true {
            if let refreshed = StepTimerRefresh.refreshed(existing: step.timers, text: step.text, extractor: extractor) {
                step.timers = refreshed
                changed += 1
            }
        }
        if changed > 0 {
            do { try context.save() } catch { return } // try again next launch
        }
        defaults.set(StepTimerRefresh.currentVersion, forKey: versionKey)
    }
}
