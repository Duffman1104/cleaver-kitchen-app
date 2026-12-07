import Core
import Foundation
import Intents
import os
import SwiftData

/// 2.5.0: one-sentence Siri adds via SiriKit's Lists domain —
/// "Add milk and eggs to my shopping list in Cleaver". Unlike App Shortcut
/// phrases (which can't carry free text), SiriKit Lists gets the spoken item
/// text straight from Siri.
///
/// Handled *in the app process* (`CleaverAppDelegate.application(_:handlerFor:)`),
/// which iOS launches in the background, rather than in a separate Intents
/// extension: the app is the one process that mirrors the App Group store to
/// CloudKit, and writing through its own `mainContext` makes new items show
/// up in an open list immediately and sync right away.
final class SiriListsHandler: NSObject, INAddTasksIntentHandling, INSetTaskAttributeIntentHandling, INDeleteTasksIntentHandling, INSearchForNotebookItemsIntentHandling, INCreateTaskListIntentHandling {
    static var listTitle: String { String(localized: "Shopping", comment: "Name of the shopping list Siri reads and edits") }
    private static let logger = Logger(subsystem: "com.bradwikholm.cleaver", category: "Siri")

    private var shoppingList: INTaskList {
        INTaskList(title: INSpeakableString(spokenPhrase: Self.listTitle), tasks: [], groupName: nil,
                   createdDateComponents: nil, modifiedDateComponents: nil, identifier: "cleaver-shopping")
    }

    // MARK: Add ("Add milk and eggs to my Cleaver list")

    func resolveTargetTaskList(for intent: INAddTasksIntent) async -> INTaskListResolutionResult {
        // Cleaver has one shopping list; any list name (or none) goes there.
        .success(with: shoppingList)
    }

    func resolveTaskTitles(for intent: INAddTasksIntent) async -> [INSpeakableStringResolutionResult] {
        guard let titles = intent.taskTitles, !titles.isEmpty else { return [.needsValue()] }
        return titles.map { .success(with: $0) }
    }

    func handle(intent: INAddTasksIntent) async -> INAddTasksIntentResponse {
        let raw = (intent.taskTitles ?? []).map(\.spokenPhrase)
        let entries = await MainActor.run { VoiceListParser.parse(titles: raw, known: ShoppingHistory.names()) }
        SiriDiagnostics.record("add titles=\(raw) list=\(intent.targetTaskList?.title.spokenPhrase ?? "nil") -> \(entries.map(\.item))")
        guard !entries.isEmpty else { return INAddTasksIntentResponse(code: .failure, userActivity: nil) }
        do {
            let (added, already) = try await MainActor.run { () throws -> ([String], [String]) in
                let manager = ShoppingListManager(modelContext: SharedModelContainer.shared.mainContext)
                var added: [String] = [], already: [String] = []
                for e in entries {
                    if try manager.addVoiceItem(named: e.item, quantity: e.quantity) { added.append(e.item) } else { already.append(e.item) }
                }
                return (added, already)
            }
            SiriDiagnostics.record("add -> added=\(added) already=\(already)")
            // SiriKit speaks its own template, so to match the App Intent's
            // "already on your list" we hand back a user activity Siri can
            // show, and only claim the items we actually added.
            let activity: NSUserActivity? = already.isEmpty ? nil : {
                let a = NSUserActivity(activityType: "com.bradwikholm.cleaver.siri.alreadyOnList")
                let list = L10n.list(already)
                a.title = already.count == 1
                    ? String(localized: "\(list) is already on your list.", comment: "One item")
                    : String(localized: "\(list) are already on your list.", comment: "Several items")
                return a
            }()
            let response = INAddTasksIntentResponse(code: .success, userActivity: activity)
            response.modifiedTaskList = shoppingList
            response.addedTasks = added.map {
                INTask(title: INSpeakableString(spokenPhrase: $0), status: .notCompleted, taskType: .completable,
                       spatialEventTrigger: nil, temporalEventTrigger: nil, createdDateComponents: nil,
                       modifiedDateComponents: nil, identifier: $0)
            }
            return response
        } catch {
            Self.logger.error("Siri add failed: \(String(describing: error), privacy: .public)")
            return INAddTasksIntentResponse(code: .failure, userActivity: nil)
        }
    }

    // MARK: Remove ("Mark butter as done in Cleaver", "Delete milk from my Cleaver list")
    // Both check the item off (see `ShoppingListManager.checkOffVoiceItem`).

    func resolveTargetTask(for intent: INSetTaskAttributeIntent) async -> INTaskResolutionResult {
        guard let task = intent.targetTask else { return .needsValue() }
        return .success(with: task)
    }

    func handle(intent: INSetTaskAttributeIntent) async -> INSetTaskAttributeIntentResponse {
        let raw = intent.targetTask?.title.spokenPhrase ?? ""
        guard intent.status == .completed else {
            SiriDiagnostics.record("sirikit setAttribute status=\(intent.status.rawValue) raw=\(raw) (ignored)")
            return INSetTaskAttributeIntentResponse(code: .failure, userActivity: nil)
        }
        let ok = !(await removeSpoken([raw], path: "sirikitSetAttribute")).isEmpty
        let r = INSetTaskAttributeIntentResponse(code: ok ? .success : .failure, userActivity: nil)
        if let t = intent.targetTask {
            r.modifiedTask = INTask(title: t.title, status: .completed, taskType: .completable, spatialEventTrigger: nil,
                                    temporalEventTrigger: nil, createdDateComponents: nil, modifiedDateComponents: nil, identifier: t.identifier)
        }
        return r
    }

    func resolveTaskList(for intent: INDeleteTasksIntent) async -> INDeleteTasksTaskListResolutionResult {
        .success(with: shoppingList)
    }

    func resolveTasks(for intent: INDeleteTasksIntent) async -> [INDeleteTasksTaskResolutionResult] {
        guard let tasks = intent.tasks, !tasks.isEmpty else { return [.needsValue()] }
        return tasks.map { .success(with: $0) }
    }

    func handle(intent: INDeleteTasksIntent) async -> INDeleteTasksIntentResponse {
        let tasks = intent.tasks ?? []
        let removed = await removeSpoken(tasks.map(\.title.spokenPhrase), path: "sirikitDelete")
        let r = INDeleteTasksIntentResponse(code: removed.isEmpty ? .failure : .success, userActivity: nil)
        // Only report what was actually checked off.
        r.deletedTasks = removed.map {
            INTask(title: INSpeakableString(spokenPhrase: $0), status: .completed, taskType: .completable,
                   spatialEventTrigger: nil, temporalEventTrigger: nil, createdDateComponents: nil,
                   modifiedDateComponents: nil, identifier: $0)
        }
        return r
    }

    /// Returns the items actually checked off (empty if none).
    private func removeSpoken(_ titles: [String], path: String) async -> [String] {
        await MainActor.run {
            let names = VoiceListParser.parse(titles: titles, known: ShoppingHistory.names()).map(\.item)
            return (try? ShoppingHistory.removeDetailed(names, raw: titles.joined(separator: " | "), path: path))?.removed ?? []
        }
    }

    // MARK: Read ("What's on my Cleaver shopping list")

    func handle(intent: INSearchForNotebookItemsIntent) async -> INSearchForNotebookItemsIntentResponse {
        let items: [String] = await MainActor.run {
            ((try? SharedModelContainer.shared.mainContext.fetch(FetchDescriptor<ShoppingItem>())) ?? [])
                .filter { !$0.isChecked }.map(\.item)
        }
        SiriDiagnostics.record("sirikit search title=\(intent.title?.spokenPhrase ?? "nil") -> \(items)")
        let response = INSearchForNotebookItemsIntentResponse(code: .success, userActivity: nil)
        let list = shoppingList
        let tasks = items.map {
            INTask(title: INSpeakableString(spokenPhrase: $0), status: .notCompleted, taskType: .completable,
                   spatialEventTrigger: nil, temporalEventTrigger: nil, createdDateComponents: nil,
                   modifiedDateComponents: nil, identifier: $0)
        }
        response.taskLists = [INTaskList(title: list.title, tasks: tasks, groupName: nil, createdDateComponents: nil,
                                         modifiedDateComponents: nil, identifier: list.identifier)]
        return response
    }

    // MARK: Create list ("Create a shopping list in Cleaver") — there's only one, so say it exists.

    func handle(intent: INCreateTaskListIntent) async -> INCreateTaskListIntentResponse {
        let response = INCreateTaskListIntentResponse(code: .success, userActivity: nil)
        response.createdTaskList = shoppingList
        return response
    }
}

/// DEBUG builds only: last 30 Siri requests (raw text Siri handed over) in App Group defaults,
/// so a failed real-device phrase can be diagnosed later by copying the
/// group plist off the phone. Item names only; nothing leaves the device.
enum SiriDiagnostics {
    static func record(_ line: String) {
        #if DEBUG
        let defaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard
        var log = defaults.stringArray(forKey: "siriDiagnostics") ?? []
        log.append("\(Date().formatted(.iso8601)) \(line)")
        defaults.set(Array(log.suffix(30)), forKey: "siriDiagnostics")
        #endif
    }
}
