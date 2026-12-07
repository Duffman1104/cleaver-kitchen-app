import Core
import Foundation

/// Bridges an `AppIntent`'s `perform()` — which runs with no access to the
/// live SwiftUI view hierarchy, and may even run before the app has
/// launched — to the app once it's actually running: `StartCookingIntent`
/// sets `pendingCookRecipeID`, and `RootView` observes it to look the
/// recipe up and present `CookingModeView` for it.
@MainActor
final class AppIntentBridge: ObservableObject {
    static let shared = AppIntentBridge()

    @Published var pendingCookRecipeID: UUID?
    /// A built-in sample menu to add (if missing) and open in Cook Together:
    /// set by `cleaver://sample/<menu>` links, the empty Library and Settings;
    /// `RootView` observes it.
    @Published var pendingSampleMenu: SampleDinner.Menu?

    private init() {}
}
