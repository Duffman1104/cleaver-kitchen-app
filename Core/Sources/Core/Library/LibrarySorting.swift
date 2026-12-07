import Foundation

/// 2.4.0 (Fix & Polish 3.1): the flat (non-A–Z) library orders.
public enum LibrarySorting {
    /// Most recently cooked first; never-cooked recipes after, newest first.
    public static func recentlyCooked<T>(_ items: [T], lastCooked: (T) -> Date?, created: (T) -> Date) -> [T] {
        items.enumerated().sorted { lhs, rhs in
            switch (lastCooked(lhs.element), lastCooked(rhs.element)) {
            case let (l?, r?) where l != r: return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                let lc = created(lhs.element), rc = created(rhs.element)
                return lc != rc ? lc > rc : lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// Quickest first by prep + cook minutes; recipes with no time last (A–Z).
    public static func cookTime<T>(_ items: [T], minutes: (T) -> Int?, title: (T) -> String) -> [T] {
        items.enumerated().sorted { lhs, rhs in
            switch (minutes(lhs.element), minutes(rhs.element)) {
            case let (l?, r?) where l != r: return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                let order = title(lhs.element).localizedCaseInsensitiveCompare(title(rhs.element))
                return order != .orderedSame ? order == .orderedAscending : lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// prep + cook, or nil when neither is known.
    public static func totalMinutes(prep: Int?, cook: Int?) -> Int? {
        guard prep != nil || cook != nil else { return nil }
        let total = (prep ?? 0) + (cook ?? 0)
        return total > 0 ? total : nil
    }
}
