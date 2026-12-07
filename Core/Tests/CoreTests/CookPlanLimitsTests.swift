import Testing
@testable import Core

@Suite("CookPlanLimits")
struct CookPlanLimitsTests {
    @Test("free dish limit is 2")
    func limitValue() {
        #expect(CookPlanLimits.freeDishLimit == 2)
    }

    @Test("free users may plan up to the limit, not beyond")
    func freeUsers() {
        #expect(CookPlanLimits.allows(dishCount: 0, isPro: false))
        #expect(CookPlanLimits.allows(dishCount: 1, isPro: false))
        #expect(CookPlanLimits.allows(dishCount: 2, isPro: false))
        #expect(!CookPlanLimits.allows(dishCount: 3, isPro: false))
        #expect(!CookPlanLimits.allows(dishCount: 10, isPro: false))
    }

    @Test("Pro users are unrestricted")
    func proUsers() {
        #expect(CookPlanLimits.allows(dishCount: 3, isPro: true))
        #expect(CookPlanLimits.allows(dishCount: 50, isPro: true))
    }

    @Test("adding a third dish is blocked for free users only")
    func canAdd() {
        #expect(CookPlanLimits.canAddDish(currentCount: 1, isPro: false))
        #expect(!CookPlanLimits.canAddDish(currentCount: 2, isPro: false))
        #expect(CookPlanLimits.canAddDish(currentCount: 2, isPro: true))
    }
}
