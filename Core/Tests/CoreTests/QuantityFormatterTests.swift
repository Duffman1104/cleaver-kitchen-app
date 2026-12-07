import Testing
@testable import Core

@Suite("QuantityFormatter")
struct QuantityFormatterTests {
    @Test func wholeNumbers() {
        #expect(QuantityFormatter.string(for: 2) == "2")
        #expect(QuantityFormatter.string(for: 12) == "12")
    }

    @Test func commonFractions() {
        #expect(QuantityFormatter.string(for: 0.75) == "¾")
        #expect(QuantityFormatter.string(for: 0.5) == "½")
        #expect(QuantityFormatter.string(for: 1.0 / 3) == "⅓")
        #expect(QuantityFormatter.string(for: 1.5) == "1½")
        #expect(QuantityFormatter.string(for: 2.0 / 3 * 2) == "1⅓")
        #expect(QuantityFormatter.string(for: 0.125) == "⅛")
    }

    @Test func nearWholeRoundsCleanly() {
        #expect(QuantityFormatter.string(for: 2.999) == "3")
        #expect(QuantityFormatter.string(for: 3.004) == "3")
    }

    @Test func oddValuesUseTrimmedDecimals() {
        #expect(QuantityFormatter.string(for: 0.6) == "0.6")
        #expect(QuantityFormatter.string(for: 1.45) == "1.45")
    }

    @Test func metricUsesDecimals() {
        #expect(QuantityFormatter.string(for: 0.5, useFractions: false) == "0.5")
        #expect(QuantityFormatter.string(for: 1.25, useFractions: false) == "1.25")
        #expect(QuantityFormatter.isMetric("ml"))
        #expect(QuantityFormatter.isMetric("Kg"))
        #expect(!QuantityFormatter.isMetric("cup"))
        #expect(!QuantityFormatter.isMetric(nil))
    }
}
