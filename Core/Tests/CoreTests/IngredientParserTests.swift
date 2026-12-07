import Testing
@testable import Core

@Suite("IngredientParser")
struct IngredientParserTests {
    let parser = IngredientParser()

    @Test("spec example: quantity, unit, item, prep, and note")
    func specExample() {
        let result = parser.parse("2 cups yellow onion, diced (about 1 large)")
        #expect(result.quantity == 2)
        #expect(result.unit == "cup")
        #expect(result.item == "yellow onion")
        #expect(result.prep == "diced")
        #expect(result.note == "about 1 large")
        #expect(result.confidence == 1.0)
    }

    @Test("unicode fraction glyph")
    func unicodeFraction() {
        let result = parser.parse("½ cup sugar")
        #expect(result.quantity == 0.5)
        #expect(result.unit == "cup")
        #expect(result.item == "sugar")
    }

    @Test("ASCII mixed number")
    func mixedNumberASCII() {
        let result = parser.parse("1 1/2 tsp kosher salt")
        #expect(result.quantity == 1.5)
        #expect(result.unit == "tsp")
        #expect(result.item == "kosher salt")
    }

    @Test("decimal quantity")
    func decimalQuantity() {
        let result = parser.parse("1.5 lbs boneless chicken thighs")
        #expect(result.quantity == 1.5)
        #expect(result.unit == "lb")
        #expect(result.item == "boneless chicken thighs")
    }

    @Test("count noun with no unit word")
    func countNounNoUnit() {
        let result = parser.parse("2 large eggs")
        #expect(result.quantity == 2)
        #expect(result.unit == nil)
        #expect(result.item == "large eggs")
        #expect(result.confidence == 0.8)
    }

    @Test("no quantity at all")
    func noQuantity() {
        let result = parser.parse("Salt to taste")
        #expect(result.quantity == nil)
        #expect(result.unit == nil)
        #expect(result.item == "Salt to taste")
        #expect(result.confidence == 0.6)
        #expect(!result.needsFallback)
    }

    @Test("clove unit and prep")
    func cloveUnit() {
        let result = parser.parse("3 cloves garlic, minced")
        #expect(result.quantity == 3)
        #expect(result.unit == "clove")
        #expect(result.item == "garlic")
        #expect(result.prep == "minced")
    }

    @Test("abbreviated unit with trailing period")
    func abbreviatedUnitWithPeriod() {
        let result = parser.parse("2 tbsp. olive oil")
        #expect(result.quantity == 2)
        #expect(result.unit == "tbsp")
        #expect(result.item == "olive oil")
    }

    @Test("originalText is preserved verbatim")
    func originalTextPreserved() {
        let source = "  2 cups yellow onion, diced (about 1 large)  "
        let result = parser.parse(source)
        #expect(result.originalText == source.trimmingCharacters(in: .whitespaces))
    }

    @Test("ordering is threaded through")
    func ordering() {
        let result = parser.parse("1 cup flour", order: 3)
        #expect(result.order == 3)
    }

    // MARK: CK-04 audit rows

    @Test("CK-04: hyphenated mixed number")
    func hyphenMixedNumber() {
        let result = parser.parse("1-1/2 cups flour")
        #expect(result.quantity == 1.5)
        #expect(result.unit == "cup")
        #expect(result.item == "flour")
    }

    @Test("CK-04: range starting with a fraction keeps the low end")
    func fractionRange() {
        let result = parser.parse("1/2-1 cup sugar")
        #expect(result.quantity == 0.5)
        #expect(result.unit == "cup")
        #expect(result.item == "sugar")
    }

    @Test("CK-04: two-word unit fl oz")
    func fluidOunces() {
        let result = parser.parse("8 fl oz milk")
        #expect(result.quantity == 8)
        #expect(result.unit == "fl oz")
        #expect(result.item == "milk")
        let spelled = parser.parse("12 fluid ounces orange juice")
        #expect(spelled.unit == "fl oz")
        #expect(spelled.item == "orange juice")
    }

    @Test("CK-04: capital T is tablespoon, lowercase t is teaspoon")
    func capitalT() {
        let tbsp = parser.parse("2 T butter")
        #expect(tbsp.quantity == 2)
        #expect(tbsp.unit == "tbsp")
        #expect(tbsp.item == "butter")
        let tsp = parser.parse("1 t vanilla")
        #expect(tsp.unit == "tsp")
        #expect(tsp.item == "vanilla")
    }

    @Test("range ending in a mixed number and glyph ranges")
    func otherRanges() {
        #expect(parser.parse("1 1/2-2 cups stock").quantity == 1.5)
        #expect(parser.parse("½-1 tsp chili flakes").quantity == 0.5)
        #expect(parser.parse("2 to 3 tbsp honey").quantity == 2)
        #expect(parser.parse("2-3 tbsp honey").unit == "tbsp")
    }

    @Test("a one-letter unit must stand alone")
    func tBone() {
        let result = parser.parse("2 T-bone steaks")
        #expect(result.quantity == 2)
        #expect(result.unit == nil)
        #expect(result.item == "T-bone steaks")
    }
}
