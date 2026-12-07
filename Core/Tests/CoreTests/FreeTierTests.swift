import Testing
@testable import Core

@Suite("FreeTier")
struct FreeTierTests {
    @Test("Free users can add until the 15th recipe; Pro is unlimited")
    func canAdd() {
        #expect(FreeTier.canAddRecipe(existingCount: 0, isPro: false))
        #expect(FreeTier.canAddRecipe(existingCount: 14, isPro: false))
        #expect(!FreeTier.canAddRecipe(existingCount: 15, isPro: false))
        #expect(!FreeTier.canAddRecipe(existingCount: 40, isPro: false))
        #expect(FreeTier.canAddRecipe(existingCount: 15, isPro: true))
        #expect(FreeTier.canAddRecipe(existingCount: 400, isPro: true))
    }

    @Test("Bulk adds (backup restore) are trimmed to the remaining free slots")
    func allowedCount() {
        #expect(FreeTier.allowedCount(adding: 5, existingCount: 0, isPro: false) == 5)
        #expect(FreeTier.allowedCount(adding: 30, existingCount: 0, isPro: false) == 15)
        #expect(FreeTier.allowedCount(adding: 30, existingCount: 10, isPro: false) == 5)
        #expect(FreeTier.allowedCount(adding: 30, existingCount: 15, isPro: false) == 0)
        #expect(FreeTier.allowedCount(adding: 30, existingCount: 22, isPro: false) == 0)
        #expect(FreeTier.allowedCount(adding: 30, existingCount: 22, isPro: true) == 30)
        #expect(FreeTier.allowedCount(adding: 0, existingCount: 3, isPro: false) == 0)
    }
}
