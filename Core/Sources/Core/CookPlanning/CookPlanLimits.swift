import Foundation

/// Free-tier limits for Cook Together (multi-dish planner).
///
/// Free users can build and run any number of plans, but each plan may
/// include at most `freeDishLimit` dishes. Cleaver Pro is unrestricted.
public enum CookPlanLimits {
    /// Most dishes a free user can put in one plan.
    public static let freeDishLimit = 2

    /// Whether a plan with `dishCount` dishes is allowed for this user.
    public static func allows(dishCount: Int, isPro: Bool) -> Bool {
        isPro || dishCount <= freeDishLimit
    }

    /// The built-in sample menus (e.g. the 5-dish Thanksgiving practice run)
    /// are a free preview: a plan made only of sample recipes is never
    /// limited. Any of the user's own recipes in the plan → normal rule.
    public static func allows(dishCount: Int, isPro: Bool, onlySampleRecipes: Bool) -> Bool {
        onlySampleRecipes || allows(dishCount: dishCount, isPro: isPro)
    }

    /// Whether a free user (not Pro) could add one more dish to a selection
    /// that already has `currentCount` dishes.
    public static func canAddDish(currentCount: Int, isPro: Bool) -> Bool {
        allows(dishCount: currentCount + 1, isPro: isPro)
    }
}
