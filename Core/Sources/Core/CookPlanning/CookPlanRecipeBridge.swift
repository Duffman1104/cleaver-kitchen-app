import Foundation

extension Recipe {
    /// This recipe as a schedulable dish. Steps are taken in `order`.
    public func cookPlanDish() -> CookPlanDishInput {
        let sorted = (steps ?? []).sorted { $0.order < $1.order }
        return CookPlanDishBuilder().dish(
            id: id,
            title: title,
            prepMinutes: prepMinutes,
            cookMinutes: cookMinutes,
            steps: sorted.map { CookPlanRecipeStep(text: $0.text, timers: $0.timers) }
        )
    }
}
