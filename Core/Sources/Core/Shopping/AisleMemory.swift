import Foundation

/// 2.4.0 (Fix & Polish 3.9): aisles the user picked by hand, remembered per
/// item name **on this device only** (UserDefaults — not synced, no SwiftData
/// or CloudKit schema change). `AisleCategorizer.aisle(forItem:)` checks this
/// first, so the next "coffee" lands where you put the last one.
public enum AisleMemory {
    public static let key = "aisleMemoryV1"
    nonisolated(unsafe) public static var defaults: UserDefaults = .standard

    static func normalizedKey(_ item: String) -> String {
        AisleCategorizer.words(in: item)
            .map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 }
            .joined(separator: " ")
    }

    public static func all() -> [String: String] {
        defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    public static func lookup(_ item: String) -> String? {
        let k = normalizedKey(item)
        return k.isEmpty ? nil : all()[k]
    }

    public static func remember(_ aisle: String, for item: String) {
        let k = normalizedKey(item)
        guard !k.isEmpty else { return }
        var map = all()
        map[k] = aisle
        defaults.set(map, forKey: key)
    }

    public static func forgetAll() {
        defaults.removeObject(forKey: key)
    }
}
