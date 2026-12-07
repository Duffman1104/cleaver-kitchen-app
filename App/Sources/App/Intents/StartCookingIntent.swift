import AppIntents

/// "Hey Siri, start cooking [recipe] with Cleaver" / a Shortcuts action.
/// `perform()` can't present UI itself — it hands the chosen recipe off to
/// `AppIntentBridge`, which `RootView` watches to actually open
/// `CookingModeView` once the app (which `openAppWhenRun` brings to the
/// foreground) is running.
struct StartCookingIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Cooking"
    static let description = IntentDescription("Opens Cleaver Kitchen and starts Cooking Mode for a recipe.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Recipe")
    var recipe: RecipeEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppIntentBridge.shared.pendingCookRecipeID = recipe.id
        return .result()
    }
}
