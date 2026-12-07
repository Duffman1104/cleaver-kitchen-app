import AppIntents
import Core
import Foundation
import SwiftData

/// 2.5.0: "Hey Siri, add milk and eggs to my Cleaver list". Runs in the
/// background (no app launch) against `SharedModelContainer.shared`, the same
/// App Group store the app and CloudKit mirroring use, so items show up in the
/// open app immediately and sync to the user's other devices.
struct AddToShoppingListIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Shopping List"
    static let description = IntentDescription("Adds one or more items to your Cleaver Kitchen shopping list. Say several at once, like “milk and eggs”.")
    static let openAppWhenRun = false

    @Parameter(title: "Item", requestValueDialog: "What would you like to add?")
    var item: String

    @Parameter(title: "Quantity", inclusiveRange: (1, 999))
    var quantity: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$quantity) \(\.$item) to the shopping list")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let entries = VoiceListParser.parse(item, defaultQuantity: quantity.map(Double.init), known: ShoppingHistory.names())
        SiriDiagnostics.record("appIntent item=\"\(item)\" -> \(entries.map(\.item))")
        guard !entries.isEmpty else {
            throw $item.needsValueError("What would you like to add?")
        }
        let manager = ShoppingListManager(modelContext: SharedModelContainer.shared.mainContext)
        var added: [String] = []
        var already: [String] = []
        for entry in entries {
            if try manager.addVoiceItem(named: entry.item, quantity: entry.quantity) {
                added.append(entry.item)
            } else {
                already.append(entry.item)
            }
        }
        var message = ""
        if !added.isEmpty {
            let list = L10n.list(added)
            message = String(localized: "Added \(list) to your shopping list.")
        }
        if !already.isEmpty {
            let list = L10n.capitalizedFirst(L10n.list(already))
            let sentence = already.count == 1
                ? String(localized: "\(list) was already on your list.", comment: "One item")
                : String(localized: "\(list) were already on your list.", comment: "Several items")
            message += (message.isEmpty ? "" : " ") + sentence
        }
        return .result(dialog: IntentDialog(full: LocalizedStringResource(stringLiteral: message), supporting: LocalizedStringResource(stringLiteral: message)))
    }
}

struct ReadShoppingListIntent: AppIntent {
    static let title: LocalizedStringResource = "What's on My Shopping List"
    static let description = IntentDescription("Reads the items still to buy on your Cleaver Kitchen shopping list.")
    static let openAppWhenRun = false

    /// Spoken, not just shown: a plain `ProvidesDialog` result (no returned
    /// value and no snippet view), whose `full` text Siri reads aloud in
    /// every mode — hands-free, AirPods, CarPlay and with the phone in hand.
    /// 2.5.0 build 31 also returned the items as a value, which made Siri
    /// display them as a list instead of speaking them.
    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let line = ShoppingHistory.readBackLine()
        SiriDiagnostics.record("read -> \(line)")
        return .result(dialog: IntentDialog(full: LocalizedStringResource(stringLiteral: line),
                                            supporting: LocalizedStringResource(stringLiteral: line)))
    }
}

struct RemoveFromShoppingListIntent: AppIntent {
    static let title: LocalizedStringResource = "Remove from Shopping List"
    static let description = IntentDescription("Checks items off your Cleaver Kitchen shopping list. Say several at once, like “milk and eggs”.")
    static let openAppWhenRun = false

    @Parameter(title: "Item", requestValueDialog: "What would you like to remove?")
    var item: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let line = try ShoppingHistory.remove(VoiceListParser.parse(item, known: ShoppingHistory.names()).map(\.item), raw: item, path: "appIntentRemove")
        return .result(dialog: IntentDialog(full: LocalizedStringResource(stringLiteral: line), supporting: LocalizedStringResource(stringLiteral: line)))
    }
}

enum ShoppingHistory {
    /// Everything ever on the list (checked or not) — extra words for the
    /// voice splitter, so "gochujang milk" splits once gochujang was bought.
    @MainActor
    static func names() -> [String] {
        ((try? SharedModelContainer.shared.mainContext.fetch(FetchDescriptor<ShoppingItem>())) ?? []).map(\.item)
    }

    /// Checks off each name; returns the spoken confirmation.
    @MainActor
    static func remove(_ names: [String], raw: String, path: String) throws -> String {
        try removeDetailed(names, raw: raw, path: path).line
    }

    /// Like `remove`, but also returns exactly which items were checked off.
    @MainActor
    static func removeDetailed(_ names: [String], raw: String, path: String) throws -> (line: String, removed: [String]) {
        let manager = ShoppingListManager(modelContext: SharedModelContainer.shared.mainContext)
        var removed: [String] = [], missing: [String] = []
        for n in names {
            let hit = try manager.checkOffVoiceItem(named: n)
            if hit.isEmpty { missing.append(n) } else { removed.append(contentsOf: hit.map { $0.lowercased() }) }
        }
        var line = ""
        if !removed.isEmpty {
            let list = L10n.list(removed)
            line = String(localized: "Removed \(list) from your shopping list.")
        }
        if !missing.isEmpty {
            let list = L10n.list(missing)
            line += (line.isEmpty ? "" : " ") + String(localized: "I couldn't find \(list) on your list.")
        }
        if line.isEmpty { line = String(localized: "I didn't catch what to remove.") }
        SiriDiagnostics.record("\(path) raw=\"\(raw)\" -> removed=\(removed) missing=\(missing)")
        return (line, removed)
    }

    /// "You have 3 items on your shopping list: milk, eggs, and bread."
    @MainActor
    static func readBackLine() -> String {
        let all = (try? SharedModelContainer.shared.mainContext.fetch(FetchDescriptor<ShoppingItem>())) ?? []
        SiriDiagnostics.record("read store: total=\(all.count) checked=\(all.filter(\.isChecked).count) names=\(all.map { "\($0.item)\($0.isChecked ? "(x)" : "")" })")
        let items = all
            .filter { !$0.isChecked }
            .map { item -> String in
                guard let q = item.quantity else { return item.item }
                let n = q == q.rounded() ? String(Int(q)) : String(q)
                return [n, item.unit, item.item].compactMap { $0 }.joined(separator: " ")
            }
        guard !items.isEmpty else { return String(localized: "Your shopping list is empty.") }
        let shown = Array(items.prefix(20))
        var names = shown
        let extra = items.count - shown.count
        if extra > 0 { names.append(String(localized: "\(extra) more", comment: "Last entry of a spoken shopping list, e.g. '…, and 3 more'")) }
        let list = L10n.list(names)
        let count = items.count
        return String(localized: "You have \(count) items on your shopping list: \(list).", comment: "Siri read-back; plural on the count")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
