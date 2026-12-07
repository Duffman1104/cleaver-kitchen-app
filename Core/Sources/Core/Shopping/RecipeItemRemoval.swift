import Foundation
import SwiftData

/// 2.3.1: taking a recipe's ingredients back off the shopping list without
/// losing what the user put there themselves.
///
/// Origin comes from fields every shopping item has had since 1.0 (no schema
/// change): `sourceRecipeIDs` (which recipes added it) and `isManual` (the
/// user typed it in, or added it again by hand). A store assignment
/// (`storeID != nil`, 2.3.1) also marks the item as the user's.
///
/// Rules, for each item linked to one of the target recipes:
/// - Still needed by another recipe → kept, unlinked from the target (both
///   modes; it's the other recipe's item too).
/// - `.keepMyItems` (the default) and protected (manual or store-assigned) →
///   kept and unlinked, so it becomes a plain item of the user's.
/// - Otherwise → deleted.
/// Items with no recipe link are never touched, so items from before origin
/// tracking can't be removed by a recipe action.
public enum RecipeItemRemoval {
    public enum Mode: Sendable, Equatable {
        /// "Remove recipe items only, keep my store items" (default).
        case keepMyItems
        /// "Remove all items from this recipe".
        case removeAll
    }

    /// Which recipes to take off: specific ones, or every recipe (the
    /// Shopping List's "Remove Recipe Items…").
    public enum Target: Sendable, Equatable {
        case recipes(Set<UUID>)
        case allRecipes

        func matches(_ id: UUID) -> Bool {
            switch self {
            case .recipes(let ids): ids.contains(id)
            case .allRecipes: true
            }
        }
    }

    public struct Plan {
        public var delete: [ShoppingItem] = []
        /// Kept, with the target recipes removed from `sourceRecipeIDs`.
        public var unlink: [ShoppingItem] = []
        /// Kept because they're the user's (manual / store) — a subset of
        /// `unlink`, for the confirmation copy.
        public var protected: [ShoppingItem] = []
        public var isEmpty: Bool { delete.isEmpty && unlink.isEmpty }
    }

    public static func isProtected(_ item: ShoppingItem) -> Bool {
        item.isManual || item.storeID != nil
    }

    public static func isLinked(_ item: ShoppingItem, to target: Target) -> Bool {
        item.sourceRecipeIDs.contains(where: target.matches)
    }

    public static func plan(items: [ShoppingItem], target: Target, mode: Mode = .keepMyItems) -> Plan {
        var plan = Plan()
        for item in items where isLinked(item, to: target) {
            let others = item.sourceRecipeIDs.filter { !target.matches($0) }
            if !others.isEmpty {
                plan.unlink.append(item)
            } else if mode == .keepMyItems, isProtected(item) {
                plan.unlink.append(item)
                plan.protected.append(item)
            } else {
                plan.delete.append(item)
            }
        }
        return plan
    }

    public struct Result: Equatable, Sendable {
        public var removed: Int
        public var kept: Int
    }

    @discardableResult
    public static func apply(target: Target, mode: Mode, in context: ModelContext) throws -> Result {
        let items = try context.fetch(FetchDescriptor<ShoppingItem>())
        let plan = plan(items: items, target: target, mode: mode)
        for item in plan.unlink {
            item.sourceRecipeIDs.removeAll(where: target.matches)
        }
        plan.delete.forEach(context.delete)
        try context.save()
        return Result(removed: plan.delete.count, kept: plan.unlink.count)
    }
}
