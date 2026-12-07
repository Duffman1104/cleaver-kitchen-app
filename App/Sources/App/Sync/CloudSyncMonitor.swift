import CloudKit
import Combine
import Core
import CoreData
import Foundation
import SwiftData

/// Watches iCloud sync for Settings ("iCloud sync: On, last synced 2 min
/// ago") and tidies duplicates (`SyncDeduper`) after each import from iCloud.
///
/// Sync is free for everyone in 2.2.0. When iCloud is off or signed out the
/// app keeps working on the local store; nothing here blocks or throws.
@MainActor
final class CloudSyncMonitor: ObservableObject {
    static let shared = CloudSyncMonitor()

    enum Status: Equatable {
        case checking
        case localOnly            // this build/process doesn't sync (tests, setup failed)
        case noAccount            // not signed in to iCloud
        case restricted           // parental controls / MDM
        case temporarilyUnavailable
        case syncing
        case upToDate(Date?)
        case error(String)
    }

    @Published private(set) var status: Status = .checking
    @Published private(set) var lastSync: Date?
    /// Set once the first import from iCloud has finished on this install
    /// (or there's nothing to wait for).
    @Published private(set) var initialImportFinished = false

    private var container: ModelContainer?
    private var observers: [NSObjectProtocol] = []
    private var activeEvents = Set<UUID>()

    private init() {}

    func start(container: ModelContainer) {
        guard self.container == nil else { return }
        self.container = container
        guard SharedModelContainer.isCloudKitEnabled else {
            status = .localOnly
            initialImportFinished = true
            return
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event else { return }
            let id = event.identifier, type = event.type, ended = event.endDate, error = event.error
            MainActor.assumeIsolated { self?.handle(id: id, type: type, endDate: ended, error: error) }
        })
        observers.append(center.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.refreshAccount() } }
        })
        Task { await refreshAccount() }
        dedupe()
    }

    private static var accountCheckFailed: String { String(localized: "Couldn't check your iCloud account.") }

    func refreshAccount() async {
        guard SharedModelContainer.isCloudKitEnabled else { status = .localOnly; return }
        do {
            let account = try await CKContainer(identifier: SharedModelContainer.cloudKitContainerID).accountStatus()
            switch account {
            case .available:
                // Any account-derived status clears once the account is back
                // (it used to clear only from checking/noAccount, so e.g.
                // "Paused — temporarily unavailable" stuck until the next sync).
                switch status {
                case .checking, .noAccount, .restricted, .temporarilyUnavailable:
                    status = .upToDate(lastSync)
                case .error(let message) where message == Self.accountCheckFailed:
                    status = .upToDate(lastSync)
                default:
                    break
                }
            case .noAccount: status = .noAccount; initialImportFinished = true
            case .restricted: status = .restricted; initialImportFinished = true
            case .temporarilyUnavailable: status = .temporarilyUnavailable
            case .couldNotDetermine: status = .error(Self.accountCheckFailed)
            @unknown default: status = .error(Self.accountCheckFailed)
            }
        } catch {
            status = .error(error.localizedDescription)
            initialImportFinished = true
        }
    }

    /// Waits (up to `timeout`) for the first iCloud import, so a fresh
    /// install doesn't greet someone with an empty Library + intro while
    /// their recipes are still on the way down.
    func waitForInitialImport(timeout: Duration) async {
        let deadline = ContinuousClock.now + timeout
        while !initialImportFinished, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func handle(id: UUID, type: NSPersistentCloudKitContainer.EventType, endDate: Date?, error: Error?) {
        if endDate == nil {
            activeEvents.insert(id)
            status = .syncing
            return
        }
        activeEvents.remove(id)
        if let error {
            let ck = error as? CKError
            switch ck?.code {
            case .notAuthenticated: status = .noAccount
            case .quotaExceeded: status = .error(String(localized: "Your iCloud storage is full, so new changes aren't uploading."))
            case .networkUnavailable, .networkFailure: status = .error(String(localized: "Offline. Changes will sync when you're back online."))
            default: status = .error(String(localized: "Sync hit a problem and will retry: \(error.localizedDescription)"))
            }
        } else {
            lastSync = endDate
            if activeEvents.isEmpty { status = .upToDate(endDate) }
        }
        if type == .import {
            initialImportFinished = true
            dedupe()
        }
    }

    /// Removes extra sample-dinner copies and merges duplicate day plans /
    /// pantries that sync brought in. Never deletes the user's own recipes.
    func dedupe() {
        guard let container else { return }
        _ = try? SyncDeduper.run(in: container.mainContext)
    }

    /// Plain-words line for Settings.
    var summary: String {
        switch status {
        case .checking: String(localized: "Checking iCloud\u{2026}")
        case .localOnly: String(localized: "Off \u{2014} recipes are saved on this device only.")
        case .noAccount: String(localized: "Off \u{2014} sign in to iCloud in the Settings app to sync. Your recipes are still saved on this device.")
        case .restricted: String(localized: "Not available \u{2014} iCloud is restricted on this device. Your recipes are saved on this device.")
        case .temporarilyUnavailable: String(localized: "Paused \u{2014} iCloud is temporarily unavailable. It will resume on its own.")
        case .syncing: String(localized: "Syncing\u{2026}")
        case .upToDate(let date):
            if let date { String(localized: "On \u{2014} last synced \(date.formatted(.relative(presentation: .named))).") } else { String(localized: "On", comment: "A setting is on (iCloud sync, Siri)") }
        case .error(let message): message
        }
    }

    var isOn: Bool {
        switch status {
        case .syncing, .upToDate: true
        default: false
        }
    }
}
