import Foundation

/// 2.3.1: shopping list stores. Pure rules (grouping, filtering, names,
/// sync dedupe); SwiftData glue is in the app's `ShoppingListManager`.
public enum ShoppingStores {
    public static let anyStoreName = "Any store"
    public static let maxNameLength = 40

    /// Trimmed, inner whitespace collapsed, capped in length.
    public static func cleanName(_ raw: String) -> String {
        let collapsed = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.prefix(maxNameLength))
    }

    static func key(_ name: String) -> String { cleanName(name).lowercased() }

    /// Why a name can't be used, or nil when it's fine. `excluding` is the
    /// store being renamed (it may keep its own name).
    public static func problem(withName raw: String, existing: [ShoppingStore], excluding: UUID? = nil) -> String? {
        let name = cleanName(raw)
        if name.isEmpty { return "Enter a store name." }
        if key(name) == key(anyStoreName) { return "\u{201C}\(anyStoreName)\u{201D} is built in." }
        if existing.contains(where: { $0.id != excluding && key($0.name) == key(name) }) {
            return "You already have a store called \u{201C}\(name)\u{201D}."
        }
        return nil
    }

    /// Stores in display order.
    public static func ordered(_ stores: [ShoppingStore]) -> [ShoppingStore] {
        stores.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            let a = $0.name.localizedLowercase, b = $1.name.localizedLowercase
            if a != b { return a < b }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    /// The store an item is really under: nil (Any store) when unassigned or
    /// when its store no longer exists / hasn't synced yet.
    public static func effectiveStoreID(of item: ShoppingItem, stores: [ShoppingStore]) -> UUID? {
        guard let id = item.storeID, stores.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    /// Which part of the list to show.
    public enum Filter: Hashable, Sendable {
        case allStores
        /// One store's items plus the Any store items (you can buy those anywhere).
        case store(UUID)
    }

    public struct Section: Identifiable {
        /// nil = Any store.
        public var storeID: UUID?
        public var title: String
        public var items: [ShoppingItem]
        public var id: String { storeID?.uuidString ?? "any-store" }
    }

    /// Items grouped by store: stores in order, then Any store. Empty
    /// sections are left out, except the filtered store (so "Costco" with
    /// nothing on it still shows its heading). Within a section: unchecked
    /// first, then by aisle, then name.
    public static func sections(items: [ShoppingItem], stores: [ShoppingStore], filter: Filter = .allStores) -> [Section] {
        let ordered = ordered(stores)
        var byStore: [UUID?: [ShoppingItem]] = [:]
        for item in items {
            byStore[effectiveStoreID(of: item, stores: stores), default: []].append(item)
        }
        func sorted(_ list: [ShoppingItem]) -> [ShoppingItem] {
            list.sorted {
                if $0.isChecked != $1.isChecked { return !$0.isChecked }
                if $0.aisle != $1.aisle { return AisleCategorizer.areInStoreOrder($0.aisle, $1.aisle) }
                return $0.item.localizedLowercase < $1.item.localizedLowercase
            }
        }
        var result: [Section] = []
        switch filter {
        case .allStores:
            for store in ordered {
                let list = byStore[store.id] ?? []
                if !list.isEmpty { result.append(Section(storeID: store.id, title: store.name, items: sorted(list))) }
            }
        case .store(let id):
            if let store = ordered.first(where: { $0.id == id }) {
                result.append(Section(storeID: id, title: store.name, items: sorted(byStore[id] ?? [])))
            }
        }
        let any = byStore[nil] ?? []
        if !any.isEmpty { result.append(Section(storeID: nil, title: anyStoreName, items: sorted(any))) }
        return result
    }

    /// The filter to use when the remembered one points at a store that's gone.
    public static func validated(_ filter: Filter, stores: [ShoppingStore]) -> Filter {
        if case .store(let id) = filter, !stores.contains(where: { $0.id == id }) { return .allStores }
        return filter
    }

    /// Same-name stores (case-insensitive) created on two devices: for each
    /// extra copy, the store its items move to. Keeps the oldest, ties by id,
    /// so every device picks the same keeper.
    public static func duplicates(in stores: [ShoppingStore]) -> [(extra: ShoppingStore, keeper: ShoppingStore)] {
        let groups = Dictionary(grouping: stores) { key($0.name) }
        var pairs: [(ShoppingStore, ShoppingStore)] = []
        for (_, group) in groups where group.count > 1 {
            let keeper = group.min {
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.id.uuidString < $1.id.uuidString
            }!
            pairs += group.filter { $0 !== keeper }.map { ($0, keeper) }
        }
        return pairs
    }
}
