import Foundation

/// 2.3.1: "Ready for the real one? Add your recipes" after a sample menu is
/// cooked through in Cook Together. Shown at most once per sample menu.
public struct SampleNudgePolicy {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func key(_ menu: SampleDinner.Menu) -> String { "engagement.sampleNudgeShown.\(menu.rawValue)" }

    public func hasShown(_ menu: SampleDinner.Menu) -> Bool { defaults.bool(forKey: Self.key(menu)) }

    /// The menu to nudge about after finishing a plan of `dishIDs`, if any:
    /// the plan must be made only of sample dishes and that menu's nudge not
    /// shown yet.
    public func menuToNudge(afterFinishing dishIDs: [UUID]) -> SampleDinner.Menu? {
        guard let menu = SampleDinner.Menu(planDishIDs: dishIDs), !hasShown(menu) else { return nil }
        return menu
    }

    public func markShown(_ menu: SampleDinner.Menu) {
        defaults.set(true, forKey: Self.key(menu))
    }

    public func reset() {
        SampleDinner.Menu.allCases.forEach { defaults.removeObject(forKey: Self.key($0)) }
    }
}

extension SampleDinner.Menu {
    /// Stable recipe ids of this menu's dishes.
    public var dishIDs: Set<UUID> { Set(dishes.map(SampleDinner.stableID(for:))) }

    /// The sample menu a Cook Together plan was made from: every dish must be
    /// a built-in sample. A plan mixing both menus' dishes counts as the
    /// menu it shares the most dishes with (Thanksgiving on a tie).
    public init?(planDishIDs: [UUID]) {
        let ids = Set(planDishIDs)
        guard !ids.isEmpty else { return nil }
        let all = SampleDinner.Menu.allCases.reduce(into: Set<UUID>()) { $0.formUnion($1.dishIDs) }
        guard ids.isSubset(of: all) else { return nil }
        var best: SampleDinner.Menu?
        var bestCount = 0
        // Thanksgiving first so it wins a tie.
        for menu in [SampleDinner.Menu.thanksgiving, .dinner] {
            let count = menu.dishIDs.intersection(ids).count
            if count > bestCount {
                best = menu
                bestCount = count
            }
        }
        guard let best else { return nil }
        self = best
    }
}
