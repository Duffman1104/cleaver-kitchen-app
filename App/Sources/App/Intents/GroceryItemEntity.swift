import AppIntents
import Core
import Foundation
import Intents
import SwiftData

/// 2.5.0 backup path for one-sentence adds through App Shortcuts: phrases may
/// only contain entity/enum parameters, so Siri can match "Add milk to my
/// Cleaver list" when "milk" is a known item — common groceries plus
/// everything that has been on this user's list. Anything else falls to
/// SiriKit Lists (`SiriListsHandler`) or the free-text `AddToShoppingListIntent`.
struct GroceryItemEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Grocery Item"
    static let defaultQuery = GroceryItemQuery()
    var id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }

    /// Keeps App Shortcut expansions under Apple's ~1,000 cap (see CleaverShortcuts).
    static let phraseBudget = 75

    static let common = [
        "milk", "eggs", "bread", "butter", "cheese", "yogurt", "coffee", "tea", "sugar", "flour", "rice", "pasta",
        "chicken", "ground beef", "bacon", "salmon", "apples", "bananas", "lemons", "limes", "onions", "garlic",
        "potatoes", "tomatoes", "lettuce", "spinach", "carrots", "avocados", "olive oil", "salt", "pepper",
        "cereal", "orange juice", "paper towels", "toilet paper", "dish soap", "water", "cream", "berries", "oranges",
    ]
}

struct GroceryItemQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [GroceryItemEntity] {
        identifiers.map(GroceryItemEntity.init(id:))
    }
    func entities(matching string: String) async throws -> [GroceryItemEntity] {
        // Free text from the Shortcuts editor is fine as-is.
        let s = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return s.isEmpty ? [] : [GroceryItemEntity(id: s)]
    }
    @MainActor
    func suggestedEntities() async throws -> [GroceryItemEntity] {
        let history = ((try? SharedModelContainer.shared.mainContext.fetch(FetchDescriptor<ShoppingItem>())) ?? [])
            .map { $0.item.lowercased().trimmingCharacters(in: .whitespaces) }
        var seen = Set<String>()
        return (history + GroceryItemEntity.common).filter { !$0.isEmpty && seen.insert($0).inserted }
            .prefix(GroceryItemEntity.phraseBudget).map(GroceryItemEntity.init(id:))
    }
}

struct AddKnownItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Grocery Item"
    static let description = IntentDescription("Adds a grocery item to your Cleaver Kitchen shopping list.")
    static let openAppWhenRun = false

    @Parameter(title: "Item")
    var item: GroceryItemEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SiriDiagnostics.record("knownItem \(item.id)")
        let manager = ShoppingListManager(modelContext: SharedModelContainer.shared.mainContext)
        let isNew = try manager.addVoiceItem(named: item.id, quantity: nil)
        CleaverShortcuts.updateAppShortcutParameters()
        let name = item.id
        let capitalized = L10n.capitalizedFirst(name)
        if isNew {
            return .result(dialog: "Added \(name) to your shopping list.")
        }
        return .result(dialog: "\(capitalized) is already on your list.")
    }
}

struct RemoveKnownItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Remove Grocery Item"
    static let description = IntentDescription("Checks a grocery item off your Cleaver Kitchen shopping list.")
    static let openAppWhenRun = false

    @Parameter(title: "Item")
    var item: GroceryItemEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let line = try ShoppingHistory.remove([item.id], raw: item.id, path: "knownRemove")
        return .result(dialog: IntentDialog(full: LocalizedStringResource(stringLiteral: line), supporting: LocalizedStringResource(stringLiteral: line)))
    }
}

enum SiriSetup {
    /// At launch: refresh the known-item phrases from list history. No prompt.
    @MainActor
    static func refreshPhrases() {
        CleaverShortcuts.updateAppShortcutParameters()
    }

    /// Asks for Siri permission (needed for SiriKit Lists) in context: the
    /// first time the Shopping list opens, or from Settings > Use with Siri.
    /// Does nothing once the user has answered.
    @MainActor
    static func requestPermissionIfNeeded() {
        guard INPreferences.siriAuthorizationStatus() == .notDetermined,
              !ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-UITest") }) else { return }
        INPreferences.requestSiriAuthorization { _ in
            Task { @MainActor in refreshPhrases() }
        }
    }
}
