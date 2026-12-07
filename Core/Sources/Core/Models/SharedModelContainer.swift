import Foundation
import SwiftData
import os

/// The App Group both `Cleaver` and `CleaverTimerWidgetExtension` carry
/// the `com.apple.security.application-groups` entitlement for — see
/// project.yml. Unlike iCloud (which a personal/free Apple Developer team
/// can't use at all — see the `cloudKitDatabase` comment in
/// `CleaverApp.swift`), App Groups works on a free team; this is how the
/// Home Screen widget reads the app's data without CloudKit.
public enum AppGroup {
    public static let identifier = "group.com.bradwikholm.cleaver"
}

/// The one `ModelContainer` both the app and the widget extension use,
/// backed by a store inside the shared App Group container instead of
/// either process's own private sandbox (which the other can't see at
/// all). `CleaverApp` and the widget's `TimelineProvider` both go through
/// `SharedModelContainer.shared` rather than building their own.
///
/// Includes a one-time migration: every build before this one stored the
/// database at SwiftData's default (non-shared) location — confirmed live
/// via the Simulator's on-disk container, `Library/Application
/// Support/default.store`. Without copying that file to the new shared
/// location on first run, `SharedModelContainer.shared` would just find
/// nothing there and hand back an empty store — not a crash, but silently
/// invisible data loss for anyone who already has recipes saved. The copy
/// only runs when the shared location doesn't have a store yet, so it's a
/// one-time thing, not a repeated overwrite.
///
/// If the App Group container is unavailable at runtime (unsigned /
/// team-less Simulator builds that drop the application-groups entitlement,
/// SwiftUI previews, etc.), we fall back to Application Support instead of
/// `fatalError`. The app can launch; the widget and share extension simply
/// won't see that private store until signing embeds the entitlement.
public enum SharedModelContainer {
    private static let logger = Logger(subsystem: "com.bradwikholm.cleaver", category: "SharedModelContainer")

    public static let schema = Schema([
        Recipe.self, Ingredient.self, Step.self, ShoppingItem.self, Pantry.self, MealPlanDay.self,
        // 2.3.1: shopping list stores (+ optional ShoppingItem.storeID).
        ShoppingStore.self,
    ])

    /// The CloudKit container the app syncs recipes through (2.2.0+).
    public static let cloudKitContainerID = "iCloud.com.bradwikholm.cleaver"

    /// Whether this process mirrors the store to iCloud.
    ///
    /// Only the main app does. The share extension never writes the store
    /// (it hands imports to the app through App Group UserDefaults) and the
    /// widget only reads it, so both open the *same* App Group file
    /// local-only. That keeps a single CloudKit mirror per device (two
    /// processes mirroring one store would race on CloudKit metadata and
    /// could double-export), and extensions don't need the iCloud
    /// entitlement. The widget still sees synced recipes, because the app
    /// writes what it imports from iCloud into that shared file.
    public static var syncsWithICloud: Bool {
        if Bundle.main.bundleURL.pathExtension == "appex" { return false }
#if DEBUG
        // UI-test and screenshot runs seed demo data; keep it out of iCloud.
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-UITest") || $0 == "-CookPlanDemoNow" }) {
            return false
        }
#endif
        return true
    }

    /// `true` once the container was opened with CloudKit mirroring on.
    /// `false` means local-only (extensions, tests, or CloudKit setup failed
    /// — e.g. a build signed without the iCloud entitlement).
    public private(set) nonisolated(unsafe) static var isCloudKitEnabled = false

    public static let shared: ModelContainer = {
        migrateLegacyStoreIfNeeded()
        backUpStoreBeforeSchemaChangeIfNeeded()
        if syncsWithICloud {
            // Same store URL as every earlier build, so existing recipes stay
            // put and are uploaded to the user's private iCloud database.
            let cloud = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .private(cloudKitContainerID))
            do {
                let container = try ModelContainer(for: schema, configurations: [cloud])
                isCloudKitEnabled = true
                return container
            } catch {
                logger.error("CloudKit-backed container failed (\(String(describing: error), privacy: .public)); opening the same store local-only.")
            }
        }
        let configuration = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to create shared ModelContainer: \(error)")
        }
    }()

    /// `true` when the store is in the App Group (widget/share can see it).
    public static var isUsingAppGroupStore: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier) != nil
    }

    private static var storeURL: URL {
        if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier) {
            return containerURL.appendingPathComponent("Cleaver.sqlite")
        }

        logger.error("App Group container unavailable for \(AppGroup.identifier, privacy: .public); falling back to Application Support. Check DEVELOPMENT_TEAM + application-groups entitlement on the signed binary.")
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("Cleaver.sqlite")
    }

    private static var legacyStoreURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("default.store")
    }

    /// Schema changes since 2.0.x are all optional attributes that SwiftData
    /// migrates automatically (build 10: `Recipe.isSample`; build 13:
    /// `Recipe.filingLetter`; 2.3.1: `ShoppingItem.storeID` + the new
    /// `ShoppingStore` model; 2.6.0: `Recipe.autoTags`, `hiddenAutoTags`,
    /// `autoTagsVersion`). As a belt-and-braces guard for existing
    /// users' recipes, the first launch of a build with a new schema copies
    /// the existing store (with its -wal/-shm files) to
    /// `Cleaver.backup-pre-<tag>.sqlite*` next to it *before* the container
    /// opens and migrates it. Once per tag; never overwritten, never read by
    /// the app. Older tags' backups are kept too (see below).
    static let currentBackupTag = "tags-2.6.0"

    private static func backUpStoreBeforeSchemaChangeIfNeeded() {
        let source = storeURL
        let fm = FileManager.default
        let folder = source.deletingLastPathComponent()
        let marker = folder.appendingPathComponent("Cleaver.backup-pre-\(currentBackupTag).sqlite")
        guard fm.fileExists(atPath: source.path), !fm.fileExists(atPath: marker.path) else { return }
        var copiedMain = false
        for suffix in ["-wal", "-shm", ""] { // the main file last, so a half-finished copy has no marker
            let from = URL(fileURLWithPath: source.path + suffix)
            guard fm.fileExists(atPath: from.path) else { continue }
            let to = URL(fileURLWithPath: marker.path + suffix)
            do {
                try fm.copyItem(at: from, to: to)
                if suffix.isEmpty { copiedMain = true }
            } catch {
                logger.error("Pre-migration backup of \(from.lastPathComponent, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        // 2.2.0: earlier backups (e.g. pre-filingLetter) are kept, not
        // removed — the iCloud move is the biggest change yet, so every
        // restore point stays on disk.
        guard copiedMain else { return }
        logger.info("Backed up store before \(currentBackupTag, privacy: .public)")
    }

    private static func migrateLegacyStoreIfNeeded() {
        let destination = storeURL
        guard !FileManager.default.fileExists(atPath: destination.path) else { return }
        guard let legacy = legacyStoreURL, FileManager.default.fileExists(atPath: legacy.path) else { return }

        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: legacy.path + suffix)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let dest = URL(fileURLWithPath: destination.path + suffix)
            try? FileManager.default.copyItem(at: source, to: dest)
        }
    }
}
