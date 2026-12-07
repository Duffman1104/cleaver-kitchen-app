import Testing
@testable import Core

/// L10N-ES: the Spanish Cook Together cues must not change how English
/// steps are read (e.g. "marinara", "refrigerator", "incorporate").
@Suite("Spanish planning cues (L10N-ES)")
struct SpanishPlanningMarkerTests {
    @Test("Spanish cues are recognised")
    func spanish() {
        #expect(CookPlanDishBuilder.isPreheat("precalienta el horno a 400 °f."))
        #expect(CookPlanDishBuilder.isPassive("hornea 25 minutos, hasta que esté dorado."))
        #expect(CookPlanDishBuilder.isPassive("pon a hervir una olla grande de agua con sal."))
        #expect(CookPlanDishBuilder.isMakeAhead("refrigera la masa toda la noche.", seconds: nil))
        #expect(CookPlanDishBuilder.isMakeAhead("deja enfriar el pastel 2 horas para que cuaje.", seconds: 2 * 3600))
    }

    @Test("English steps read the same as before")
    func english() {
        #expect(!CookPlanDishBuilder.isPassive("stir in the marinara sauce."))
        #expect(!CookPlanDishBuilder.isMakeAhead("take the butter out of the refrigerator for 2 hours.", seconds: nil))
        #expect(!CookPlanDishBuilder.isMakeAhead("set the turkey on a rack and roast for 2 hours 45 minutes.", seconds: 165 * 60))
        #expect(CookPlanDishBuilder.isMakeAhead("let the pie cool for 2 hours so the filling sets.", seconds: 2 * 3600))
        #expect(CookPlanDishBuilder.isMakeAhead("chill until set, at least 4 hours.", seconds: 4 * 3600))
    }
}
