import Foundation

/// 3.12: one line on the shared shopping list, as stored in the
/// `SharedListItem` CloudKit record (custom zone `SharedShoppingList`).
///
/// Items are keyed by their normalized name, the same key
/// `ShoppingListManager` already uses to merge duplicates. That way sharing
/// needs **no change to the SwiftData/CloudKit `ShoppingItem` schema**.
public struct SharedListValue: Codable, Equatable, Sendable {
    public var item: String
    public var quantity: Double?
    public var unit: String?
    public var aisle: String
    public var isChecked: Bool
    public var storeName: String?
    public var addedBy: String?
    public var modifiedAt: Date

    public init(item: String, quantity: Double? = nil, unit: String? = nil, aisle: String = "Other",
                isChecked: Bool = false, storeName: String? = nil, addedBy: String? = nil,
                modifiedAt: Date = Date()) {
        self.item = item; self.quantity = quantity; self.unit = unit; self.aisle = aisle
        self.isChecked = isChecked; self.storeName = storeName; self.addedBy = addedBy
        self.modifiedAt = modifiedAt
    }

    /// True if the content matches, ignoring `modifiedAt` and `addedBy`.
    public func sameContent(as other: SharedListValue) -> Bool {
        item == other.item && quantity == other.quantity && unit == other.unit
            && aisle == other.aisle && isChecked == other.isChecked && storeName == other.storeName
    }
}

public enum SharedListKey {
    /// A stable key for an item name: trimmed, lowercased, diacritics
    /// folded, and runs of whitespace collapsed.
    public static func key(for item: String) -> String {
        item.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// CloudKit record names must be ASCII and at most 255 characters, so
    /// the key is hex-encoded (and capped).
    public static func recordName(for key: String) -> String {
        "item-" + String(key.utf8.map { String(format: "%02x", $0) }.joined().prefix(240))
    }

    public static func key(fromRecordName name: String) -> String? {
        guard name.hasPrefix("item-") else { return nil }
        let hex = Array(name.dropFirst(5))
        guard hex.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        var i = 0
        while i < hex.count {
            guard let b = UInt8(String(hex[i...i+1]), radix: 16) else { return nil }
            bytes.append(b); i += 2
        }
        return String(bytes: bytes, encoding: .utf8)
    }
}

/// The result of one reconcile pass.
public struct SharedListPlan: Equatable, Sendable {
    /// Records to upload (key → value).
    public var upload: [String: SharedListValue] = [:]
    /// Record keys to delete on the server.
    public var deleteRemote: Set<String> = []
    /// Local items to create or overwrite (key → value).
    public var applyLocal: [String: SharedListValue] = [:]
    /// Local item keys to remove.
    public var deleteLocal: Set<String> = []
    /// The baseline to persist once the plan has been applied.
    public var newBaseline: [String: SharedListValue] = [:]
    public init() {}
}

/// Pure three-way merge for the shared list. It compares the current local
/// list, the last-synced baseline and the server's current records.
///
/// Rules:
/// - Changed only locally → upload. Changed only remotely → apply locally.
/// - Changed on both sides → the later `modifiedAt` wins, except that a
///   checked state wins over unchecked (the design note's rule: if one
///   person ticked it off, it's bought).
/// - Deleted on one side and unchanged on the other → delete everywhere.
///   Deleted on one side but edited on the other → the edit survives.
public enum SharedListReconciler {
    public static func plan(local: [String: SharedListValue],
                            baseline: [String: SharedListValue],
                            remote: [String: SharedListValue]) -> SharedListPlan {
        var plan = SharedListPlan()
        let keys = Set(local.keys).union(baseline.keys).union(remote.keys)
        for key in keys {
            let l = local[key], b = baseline[key], r = remote[key]
            let localChanged = !equalContent(l, b)
            let remoteChanged = !equalContent(r, b)
            switch (localChanged, remoteChanged) {
            case (false, false):
                if let v = r ?? l { plan.newBaseline[key] = v }
            case (true, false):
                if let l {
                    plan.upload[key] = l; plan.newBaseline[key] = l
                } else if r != nil {
                    plan.deleteRemote.insert(key)
                }
            case (false, true):
                if let r {
                    plan.applyLocal[key] = r; plan.newBaseline[key] = r
                } else if l != nil {
                    plan.deleteLocal.insert(key)
                }
            case (true, true):
                switch (l, r) {
                case (nil, nil):
                    break
                case let (l?, nil):
                    plan.upload[key] = l; plan.newBaseline[key] = l
                case let (nil, r?):
                    plan.applyLocal[key] = r; plan.newBaseline[key] = r
                case let (l?, r?):
                    if l.sameContent(as: r) { plan.newBaseline[key] = r; continue }
                    var winner = l.modifiedAt >= r.modifiedAt ? l : r
                    winner.isChecked = l.isChecked || r.isChecked
                    winner.modifiedAt = max(l.modifiedAt, r.modifiedAt)
                    if !winner.sameContent(as: r) { plan.upload[key] = winner }
                    if !winner.sameContent(as: l) { plan.applyLocal[key] = winner }
                    plan.newBaseline[key] = winner
                }
            }
        }
        return plan
    }

    private static func equalContent(_ a: SharedListValue?, _ b: SharedListValue?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?): return a.sameContent(as: b)
        default: return false
        }
    }
}
