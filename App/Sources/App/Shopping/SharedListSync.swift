import CloudKit
import Core
import Foundation
import SwiftData
import os

/// 3.12: keeps the shopping list in step with a shared CloudKit zone.
///
/// The local SwiftData `ShoppingItem`s stay the list the UI shows. This
/// service mirrors them to and from the `SharedShoppingList` zone, so:
/// - the existing `CD_*` CloudKit schema is never touched, and
/// - stopping sharing simply leaves everyone with their local copy.
///
/// The owner syncs the zone in their private database. A participant syncs
/// the same zone through their shared database. In both cases a
/// `CKSyncEngine` does the transport, and `SharedListReconciler` (Core,
/// unit tested) decides what changed.
@MainActor
final class SharedListSync: ObservableObject {
    static let shared = SharedListSync()

    enum Role: String, Codable { case none, owner, participant }

    @Published private(set) var role: Role = .none
    @Published private(set) var participantCount = 0
    @Published private(set) var lastError: String?

    private let log = Logger(subsystem: "com.bradwikholm.cleaver", category: "SharedList")
    private let ckContainer = CKContainer(identifier: SharedModelContainer.cloudKitContainerID)
    private var modelContainer: ModelContainer?
    private var engine: CKSyncEngine?
    private var state = Persisted()
    /// Last server copy of each record, kept so uploads carry the change tag.
    private var serverRecords: [String: CKRecord] = [:]
    private var pendingUploads: [String: SharedListValue] = [:]
    private var reconcileTask: Task<Void, Never>?
    private var saveObserver: NSObjectProtocol?

    struct Persisted: Codable {
        var role: Role = .none
        var zoneName: String = SharedListRecord.zoneName
        var zoneOwner: String = CKCurrentUserDefaultName
        var baseline: [String: SharedListValue] = [:]
        var remote: [String: SharedListValue] = [:]
        var engineState: Data?
    }

    var isSharing: Bool { role != .none }
    private var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: state.zoneName, ownerName: state.zoneOwner) }
    private var database: CKDatabase { role == .participant ? ckContainer.sharedCloudDatabase : ckContainer.privateCloudDatabase }

    private static var stateURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("SharedShoppingList.json")
    }

    // MARK: Lifecycle

    func start(container: ModelContainer) {
        guard modelContainer == nil else { return }
        modelContainer = container
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-UITest") }) { return }
#endif
        if let data = try? Data(contentsOf: Self.stateURL),
           let decoded = try? JSONDecoder().decode(Persisted.self, from: data) {
            state = decoded
        }
        role = state.role
        saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleReconcile() }
        }
        if isSharing { startEngine() }
    }

    private func persist() {
        state.role = role
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: Self.stateURL, options: .atomic) }
    }

    private func startEngine() {
        var config = CKSyncEngine.Configuration(
            database: database,
            stateSerialization: state.engineState.flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) },
            delegate: self
        )
        config.automaticallySync = true
        engine = CKSyncEngine(config)
        Task { await refresh() }
    }

    /// Pulls from the server, then reconciles. Called on foreground.
    func refresh() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges(.init(scope: .zoneIDs([zoneID])))
            await updateParticipantCount()
        } catch {
            note(error)
        }
        reconcile()
    }

    private func scheduleReconcile() {
        guard isSharing else { return }
        reconcileTask?.cancel()
        reconcileTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.reconcile()
        }
    }

    // MARK: Owner: share / stop

    /// Creates (or fetches) the zone-wide share. On first share it also
    /// uploads the current list.
    func prepareShare() async throws -> CKShare {
        if role == .participant { throw SharedListError.notOwner }
        let status = (try? await ckContainer.accountStatus()) ?? .couldNotDetermine
        log.info("shared list: account status \(status.rawValue, privacy: .public)")
        guard status == .available else { throw SharedListError.account(status) }
        let zone = CKRecordZone(zoneName: SharedListRecord.zoneName)
        _ = try await ckContainer.privateCloudDatabase.modifyRecordZones(saving: [zone], deleting: [])
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone.zoneID)
        let share: CKShare
        if let existing = try? await ckContainer.privateCloudDatabase.record(for: shareID) as? CKShare {
            share = existing
        } else {
            let new = CKShare(recordZoneID: zone.zoneID)
            new[CKShare.SystemFieldKey.title] = String(localized: "Shopping List") as NSString
            new.publicPermission = .none
            let result = try await ckContainer.privateCloudDatabase.modifyRecords(saving: [new], deleting: [])
            switch result.saveResults[new.recordID] {
            case .success(let saved as CKShare)?:
                share = saved
            case .failure(let error)?:
                log.error("shared list: share save failed: \(String(describing: error), privacy: .public)")
                throw SharedListError.cloudKit(Self.describe(error))
            default:
                log.error("shared list: share save returned no CKShare")
                throw SharedListError.shareFailed
            }
        }
        if role != .owner {
            role = .owner
            state = Persisted(role: .owner, zoneName: SharedListRecord.zoneName, zoneOwner: CKCurrentUserDefaultName)
            persist()
            startEngine()
            reconcile()
        }
        return share
    }

    /// Owner: deletes the share, so participants lose access. Participant:
    /// leaves the share. Either way the local list stays as it is.
    func stopSharing() async {
        do {
            if role == .owner {
                // Removing the shared-list zone also removes its share, so
                // participants lose access. Only the server copy of the
                // shared list goes; this device's shopping list stays. It
                // also means a later re-share starts clean instead of
                // bringing back stale items.
                _ = try await ckContainer.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [zoneID])
            } else if role == .participant {
                // Leaving = removing the shared zone from this user's shared database.
                _ = try await ckContainer.sharedCloudDatabase.modifyRecordZones(saving: [], deleting: [zoneID])
            }
        } catch {
            note(error)
        }
        resetLocalState()
    }

    private func resetLocalState() {
        engine = nil
        role = .none
        participantCount = 0
        serverRecords = [:]
        pendingUploads = [:]
        state = Persisted()
        persist()
    }

    // MARK: Participant: accept

    func accept(_ metadata: CKShare.Metadata) async {
        do {
            _ = try await ckContainer.accept(metadata)
            let zid = metadata.share.recordID.zoneID
            engine = nil
            state = Persisted(role: .participant, zoneName: zid.zoneName, zoneOwner: zid.ownerName)
            role = .participant
            persist()
            startEngine()
        } catch {
            note(error)
        }
    }

    private func updateParticipantCount() async {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        if let share = try? await database.record(for: shareID) as? CKShare {
            participantCount = share.participants.filter { $0.acceptanceStatus == .accepted }.count
        }
    }

    // MARK: Reconcile

    private func localSnapshot(_ context: ModelContext) -> (values: [String: SharedListValue], items: [String: ShoppingItem]) {
        let items = (try? context.fetch(FetchDescriptor<ShoppingItem>())) ?? []
        let stores = (try? context.fetch(FetchDescriptor<ShoppingStore>())) ?? []
        let storeNames = Dictionary(stores.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var values: [String: SharedListValue] = [:]
        var byKey: [String: ShoppingItem] = [:]
        for item in items where !item.item.isEmpty {
            let key = SharedListKey.key(for: item.item)
            guard byKey[key] == nil else { continue }
            byKey[key] = item
            var v = SharedListValue(item: item.item, quantity: item.quantity, unit: item.unit, aisle: item.aisle,
                                    isChecked: item.isChecked, storeName: item.storeID.flatMap { storeNames[$0] })
            if let base = state.baseline[key], base.sameContent(as: v) {
                v.modifiedAt = base.modifiedAt
                v.addedBy = base.addedBy
            }
            values[key] = v
        }
        return (values, byKey)
    }

    func reconcile() {
        guard isSharing, let modelContainer else { return }
        let context = modelContainer.mainContext
        let (local, items) = localSnapshot(context)
        let plan = SharedListReconciler.plan(local: local, baseline: state.baseline, remote: state.remote)

        if !plan.applyLocal.isEmpty || !plan.deleteLocal.isEmpty {
            let stores = (try? context.fetch(FetchDescriptor<ShoppingStore>())) ?? []
            for (key, v) in plan.applyLocal {
                let target = items[key] ?? {
                    let n = ShoppingItem(item: v.item, isManual: true)
                    context.insert(n)
                    return n
                }()
                target.item = v.item
                target.quantity = v.quantity
                target.unit = v.unit
                target.aisle = v.aisle
                target.isChecked = v.isChecked
                target.storeID = v.storeName.flatMap { name in stores.first { $0.name == name }?.id }
            }
            for key in plan.deleteLocal { if let item = items[key] { context.delete(item) } }
            try? context.save()
        }

        state.baseline = plan.newBaseline
        for (key, v) in plan.upload {
            pendingUploads[key] = v
            state.remote[key] = v
        }
        for key in plan.deleteRemote {
            pendingUploads[key] = nil
            state.remote[key] = nil
        }
        persist()

        guard let engine else { return }
        let saves = plan.upload.keys.map { CKSyncEngine.PendingRecordZoneChange.saveRecord(SharedListRecord.recordID(forKey: $0, zoneID: zoneID)) }
        let deletes = plan.deleteRemote.map { CKSyncEngine.PendingRecordZoneChange.deleteRecord(SharedListRecord.recordID(forKey: $0, zoneID: zoneID)) }
        if !saves.isEmpty || !deletes.isEmpty {
            engine.state.add(pendingRecordZoneChanges: saves + deletes)
        }
    }

    // MARK: Engine events (main actor)

    fileprivate func handle(_ event: CKSyncEngine.Event) {
        switch event {
        case .stateUpdate(let update):
            state.engineState = try? JSONEncoder().encode(update.stateSerialization)
            persist()

        case .fetchedDatabaseChanges(let changes):
            if changes.deletions.contains(where: { $0.zoneID == zoneID }) {
                log.info("shared zone deleted; sharing ended")
                resetLocalState()
            }

        case .fetchedRecordZoneChanges(let changes):
            for mod in changes.modifications where mod.record.recordID.zoneID == zoneID {
                guard let (key, value) = SharedListRecord.decode(mod.record) else { continue }
                serverRecords[key] = mod.record
                state.remote[key] = value
            }
            for del in changes.deletions where del.recordID.zoneID == zoneID {
                guard let key = SharedListKey.key(fromRecordName: del.recordID.recordName) else { continue }
                serverRecords[key] = nil
                state.remote[key] = nil
            }
            persist()
            reconcile()

        case .sentRecordZoneChanges(let sent):
            for record in sent.savedRecords {
                if let (key, _) = SharedListRecord.decode(record) {
                    serverRecords[key] = record
                    pendingUploads[key] = nil
                }
            }
            var retry: [CKSyncEngine.PendingRecordZoneChange] = []
            for failure in sent.failedRecordSaves {
                let id = failure.record.recordID
                guard let key = SharedListKey.key(fromRecordName: id.recordName) else { continue }
                switch failure.error.code {
                case .serverRecordChanged:
                    // Someone else wrote first: take their copy as the remote
                    // state and let the reconciler merge it.
                    if let server = failure.error.serverRecord, let (_, v) = SharedListRecord.decode(server) {
                        serverRecords[key] = server
                        state.remote[key] = v
                    }
                    pendingUploads[key] = nil
                case .zoneNotFound where role == .owner:
                    Task { [weak self] in
                        guard let self else { return }
                        _ = try? await self.ckContainer.privateCloudDatabase.modifyRecordZones(saving: [CKRecordZone(zoneID: self.zoneID)], deleting: [])
                        self.engine?.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
                    }
                case .unknownItem:
                    serverRecords[key] = nil
                    retry.append(.saveRecord(id))
                default:
                    note(failure.error)
                }
            }
            if !retry.isEmpty { engine?.state.add(pendingRecordZoneChanges: retry) }
            persist()
            reconcile()

        case .accountChange(let change):
            // CK-08: every account-change event used to end sharing, including
            // the sign-in CKSyncEngine can report when it first starts. Only
            // sign-out and switching accounts end it now.
            let kind: SharedListAccountChange
            switch change.changeType {
            case .signIn: kind = .signIn
            case .signOut: kind = .signOut
            case .switchAccounts: kind = .switchAccounts
            @unknown default: kind = .switchAccounts
            }
            switch SharedListAccountPolicy.action(for: kind) {
            case .keepAndReupload:
                log.info("shared list: account signed in; keeping sharing and re-uploading")
                reuploadAll()
            case .endSharing:
                log.info("shared list: account signed out or switched; sharing ended")
                resetLocalState()
            }

        default:
            break
        }
    }

    /// CK-08: after a sign-in the engine has dropped its pending changes;
    /// queue every known item again, then reconcile local edits.
    private func reuploadAll() {
        guard isSharing else { return }
        for (key, value) in state.remote where pendingUploads[key] == nil {
            pendingUploads[key] = value
        }
        if let engine, !state.remote.isEmpty {
            engine.state.add(pendingRecordZoneChanges: state.remote.keys.map {
                .saveRecord(SharedListRecord.recordID(forKey: $0, zoneID: zoneID))
            })
        }
        persist()
        reconcile()
    }

    fileprivate func record(for id: CKRecord.ID) -> CKRecord? {
        guard let key = SharedListKey.key(fromRecordName: id.recordName),
              let value = pendingUploads[key] ?? state.remote[key] else { return nil }
        let record = serverRecords[key] ?? CKRecord(recordType: SharedListRecord.recordType, recordID: id)
        SharedListRecord.apply(value, to: record)
        return record
    }

    nonisolated static var quotaMessage: String {
        String(localized: "Your iCloud storage is full, so this list can't be shared from this phone. Free up space or have someone else share it with you.")
    }

    nonisolated static func describe(_ error: Error) -> String {
        if let ck = error as? CKError {
            if ck.code == .quotaExceeded || ck.partialErrorsByItemID?.values.contains(where: { ($0 as? CKError)?.code == .quotaExceeded }) == true {
                return quotaMessage
            }
            let code = ck.code.rawValue
            var text = String(localized: "CloudKit error \(code): \(ck.localizedDescription)")
            if let partial = ck.partialErrorsByItemID?.values.first { text += " — " + describe(partial) }
            return text
        }
        return error.localizedDescription
    }

    private func note(_ error: Error) {
        log.error("shared list: \(error.localizedDescription, privacy: .public)")
        lastError = error.localizedDescription
    }
}

enum SharedListError: LocalizedError {
    case notOwner, shareFailed
    case cloudKit(String)
    case account(CKAccountStatus)
    var errorDescription: String? {
        switch self {
        case .notOwner: String(localized: "Only the person who shared the list can invite others.")
        case .shareFailed: String(localized: "Couldn't create the share. Check that you're signed in to iCloud.")
        case .cloudKit(let detail): detail.hasPrefix("Your iCloud storage") || detail == SharedListSync.quotaMessage ? detail : String(localized: "Couldn't create the share. \(detail)")
        case .account(let status):
            switch status {
            case .noAccount: String(localized: "This iPhone isn't signed in to iCloud. Open Settings, tap your name, and sign in.")
            case .restricted: String(localized: "iCloud is restricted on this iPhone (Screen Time or a profile).")
            case .temporarilyUnavailable: String(localized: "iCloud is temporarily unavailable. Open Settings, tap your name, and finish any iCloud prompts, then try again.")
            default: String(localized: "Couldn't check the iCloud account (status \(status.rawValue)). Make sure iCloud Drive is on for Cleaver.")
            }
        }
    }
}

extension SharedListSync: CKSyncEngineDelegate {
    nonisolated func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await MainActor.run { self.handle(event) }
    }

    /// Fetch only the shared-list zone, never the SwiftData mirror's zone
    /// in the same private database.
    nonisolated func nextFetchChangesOptions(_ context: CKSyncEngine.FetchChangesContext,
                                             syncEngine: CKSyncEngine) async -> CKSyncEngine.FetchChangesOptions {
        let zid = await MainActor.run { self.zoneID }
        var options = context.options
        options.scope = .zoneIDs([zid])
        return options
    }

    nonisolated func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                               syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { id in
            await MainActor.run { self.record(for: id) }
        }
    }
}
