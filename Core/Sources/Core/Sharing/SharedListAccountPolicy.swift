import Foundation

/// CK-08: what the shared shopping list does when CloudKit reports an
/// iCloud account change. Mirrors `CKSyncEngine.Event.AccountChange.ChangeType`
/// so the decision is testable without CloudKit.
public enum SharedListAccountChange: Sendable, Equatable {
    case signIn
    case signOut
    case switchAccounts
}

public enum SharedListAccountPolicy {
    public enum Action: Sendable, Equatable {
        /// Same person, (re)signed in — including the sign-in event the sync
        /// engine can send the first time it starts. Keep sharing; the engine
        /// cleared its pending changes, so upload the list again.
        case keepAndReupload
        /// Signed out, or a different Apple Account: the share belongs to
        /// someone else now, so end sharing locally (the list itself stays).
        case endSharing
    }

    public static func action(for change: SharedListAccountChange) -> Action {
        switch change {
        case .signIn: .keepAndReupload
        case .signOut, .switchAccounts: .endSharing
        }
    }
}
