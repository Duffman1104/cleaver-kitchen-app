import AppIntents

/// Registers the phrases Siri/Shortcuts recognize for Cleaver's intents
/// (2.5.0 adds the shopping-list add/read pair). Both must mention `.applicationName` per App Intents' rules for
/// an auto-discoverable phrase.
/// Phrase budget: Apple caps App Shortcut phrase expansions near 1,000.
/// 4 item phrases x 3 app names x 75 suggested items = 900, plus ~50 fixed.
/// Items outside the 75 still work via SiriKit Lists and the no-item phrases.
struct CleaverShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WhatsForDinnerIntent(),
            phrases: [
                "What's for dinner in \(.applicationName)",
                "Ask \(.applicationName) what's for dinner",
            ],
            shortTitle: "What's for Dinner",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: StartCookingIntent(),
            phrases: [
                "Start cooking \(\.$recipe) with \(.applicationName)",
                "Cook \(\.$recipe) in \(.applicationName)",
            ],
            shortTitle: "Start Cooking",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: AddKnownItemIntent(),
            phrases: [
                "Add \(\.$item) to my \(.applicationName) list",
                "Add \(\.$item) to my shopping list in \(.applicationName)",
            ],
            shortTitle: "Add Grocery Item",
            systemImageName: "cart"
        )
        AppShortcut(
            intent: AddToShoppingListIntent(),
            phrases: [
                "Add to my \(.applicationName) list",
                "Add to my shopping list in \(.applicationName)",
                "Add to the \(.applicationName) shopping list",
                "\(.applicationName) add to list",
            ],
            shortTitle: "Add to Shopping List",
            systemImageName: "cart.badge.plus"
        )
        AppShortcut(
            intent: ReadShoppingListIntent(),
            phrases: [
                "What's on my \(.applicationName) list",
                "Read my \(.applicationName) shopping list",
                "What's on my shopping list in \(.applicationName)",
            ],
            shortTitle: "Read Shopping List",
            systemImageName: "list.bullet"
        )
        AppShortcut(
            intent: RemoveKnownItemIntent(),
            phrases: [
                "Remove \(\.$item) from my \(.applicationName) list",
                "Check off \(\.$item) in \(.applicationName)",
            ],
            shortTitle: "Remove Grocery Item",
            systemImageName: "cart.badge.minus"
        )
        AppShortcut(
            intent: RemoveFromShoppingListIntent(),
            phrases: [
                "Remove from my \(.applicationName) list",
                "Remove items from my shopping list in \(.applicationName)",
                "\(.applicationName) remove from list",
            ],
            shortTitle: "Remove from Shopping List",
            systemImageName: "minus.circle"
        )
    }
}
