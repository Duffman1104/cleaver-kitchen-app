import Testing
@testable import Core

/// CK-08 (verify first). At 58d05d9 `SharedListSync.handle` calls
/// `resetLocalState()` for *every* `.accountChange`, i.e. the policy is
/// "always end sharing". These tests state the intended policy; they were
/// written and run before the fix (they failed: no policy existed and the
/// only behaviour was reset-on-everything).
@Suite("SharedListAccountPolicy (CK-08)")
struct SharedListAccountPolicyTests {
    @Test("sign-in (including the engine's first start) keeps sharing and re-uploads")
    func signInKeeps() {
        #expect(SharedListAccountPolicy.action(for: .signIn) == .keepAndReupload)
    }

    @Test("sign-out ends sharing")
    func signOutEnds() {
        #expect(SharedListAccountPolicy.action(for: .signOut) == .endSharing)
    }

    @Test("switching accounts ends sharing")
    func switchEnds() {
        #expect(SharedListAccountPolicy.action(for: .switchAccounts) == .endSharing)
    }
}
