import Testing
@testable import Core

@Suite("UnitConverter")
struct UnitConverterTests {
    @Test("cup converts to milliliters")
    func cupToMilliliters() {
        let result = UnitConverter.toMetric(quantity: 1, unit: "cup")
        #expect(result?.unit == "ml")
        #expect(abs((result?.quantity ?? 0) - 236.588) < 0.01)
    }

    @Test("large volume rolls over to liters")
    func largeVolumeToLiters() {
        let result = UnitConverter.toMetric(quantity: 5, unit: "cup")
        #expect(result?.unit == "l")
        #expect(abs((result?.quantity ?? 0) - 1.18294) < 0.001)
    }

    @Test("ounces convert to grams")
    func ouncesToGrams() {
        let result = UnitConverter.toMetric(quantity: 8, unit: "oz")
        #expect(result?.unit == "g")
        #expect(abs((result?.quantity ?? 0) - 226.796) < 0.01)
    }

    @Test("large mass rolls over to kilograms")
    func largeMassToKilograms() {
        let result = UnitConverter.toMetric(quantity: 3, unit: "lb")
        #expect(result?.unit == "kg")
        #expect(abs((result?.quantity ?? 0) - 1.360776) < 0.0001)
    }

    @Test("already-metric units are not converted")
    func alreadyMetricPassesThrough() {
        #expect(UnitConverter.toMetric(quantity: 200, unit: "g") == nil)
        #expect(UnitConverter.toMetric(quantity: 1, unit: "l") == nil)
    }

    @Test("count nouns are not converted")
    func countNounsPassThrough() {
        #expect(UnitConverter.toMetric(quantity: 2, unit: "clove") == nil)
        #expect(UnitConverter.toMetric(quantity: 1, unit: "pinch") == nil)
    }

    @Test("unit matching is case-insensitive")
    func caseInsensitive() {
        #expect(UnitConverter.toMetric(quantity: 1, unit: "CUP") != nil)
        #expect(UnitConverter.toMetric(quantity: 1, unit: "Tbsp") != nil)
    }

    @Test("CK-07: display rounding — 1 cup is 235 ml, 1 tbsp is 15 ml")
    func displayRounding() {
        #expect(UnitConverter.toMetricForDisplay(quantity: 1, unit: "cup") == .init(quantity: 235, unit: "ml"))
        #expect(UnitConverter.toMetricForDisplay(quantity: 1, unit: "tbsp") == .init(quantity: 15, unit: "ml"))
        #expect(UnitConverter.toMetricForDisplay(quantity: 1, unit: "tsp") == .init(quantity: 5, unit: "ml"))
        #expect(UnitConverter.toMetricForDisplay(quantity: 6, unit: "cup") == .init(quantity: 1.4, unit: "l"))
        #expect(UnitConverter.toMetricForDisplay(quantity: 1, unit: "lb") == .init(quantity: 455, unit: "g"))
        #expect(UnitConverter.toMetricForDisplay(quantity: 3, unit: "lb") == .init(quantity: 1.4, unit: "kg"))
        #expect(UnitConverter.toMetricForDisplay(quantity: 1, unit: "oz") == .init(quantity: 28, unit: "g"))
        #expect(UnitConverter.toMetricForDisplay(quantity: 2, unit: "clove") == nil)
    }

    @Test("CK-07: formatted strings")
    func displayStrings() {
        let cup = UnitConverter.toMetricForDisplay(quantity: 1, unit: "cup")!
        #expect(QuantityFormatter.string(for: cup.quantity, useFractions: false) + " " + cup.unit == "235 ml")
        let tbsp = UnitConverter.toMetricForDisplay(quantity: 1, unit: "tbsp")!
        #expect(QuantityFormatter.string(for: tbsp.quantity, useFractions: false) + " " + tbsp.unit == "15 ml")
    }
}
