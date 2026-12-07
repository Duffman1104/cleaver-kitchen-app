import Foundation

/// Converts a US-customary cooking quantity to its metric equivalent for
/// Settings' "Use Metric Units" toggle.
///
/// Deliberately unit-to-unit only — volume→volume (into mL/L) and
/// mass→mass (into g/kg). It does not attempt ingredient-density
/// conversions like "1 cup flour → grams": that varies per ingredient (a
/// cup of flour and a cup of water aren't the same mass) and would need a
/// density table Core doesn't have. A recipe author who wrote "2 cups
/// flour" gets "473 ml flour" when toggled to metric, not a weight — which
/// is what most simple recipe apps do, and is exact rather than an
/// ingredient-specific approximation.
public enum UnitConverter {
    public struct Converted: Equatable, Sendable {
        public let quantity: Double
        public let unit: String

        public init(quantity: Double, unit: String) {
            self.quantity = quantity
            self.unit = unit
        }
    }

    private static let volumeMilliliters: [String: Double] = [
        "tsp": 4.92892,
        "tbsp": 14.7868,
        "fl oz": 29.5735,
        "cup": 236.588,
        "pt": 473.176,
        "qt": 946.353,
        "gal": 3785.41,
    ]

    private static let massGrams: [String: Double] = [
        "oz": 28.3495,
        "lb": 453.592,
    ]

    /// `nil` when `unit` is already metric (g, kg, ml, l) or isn't a
    /// recognized convertible unit (count nouns like "clove", "pinch",
    /// "large" pass through unchanged by the caller).
    public static func toMetric(quantity: Double, unit: String) -> Converted? {
        let normalized = unit.trimmingCharacters(in: .whitespaces).lowercased()

        if let mlPerUnit = volumeMilliliters[normalized] {
            let milliliters = quantity * mlPerUnit
            if milliliters >= 1000 {
                return Converted(quantity: milliliters / 1000, unit: "l")
            }
            return Converted(quantity: milliliters, unit: "ml")
        }

        if let gramsPerUnit = massGrams[normalized] {
            let grams = quantity * gramsPerUnit
            if grams >= 1000 {
                return Converted(quantity: grams / 1000, unit: "kg")
            }
            return Converted(quantity: grams, unit: "g")
        }

        return nil
    }

    /// CK-07: metric amounts for display without false precision. ml and g
    /// round to the nearest 5 at 100 or more and to the nearest 1 below
    /// that; l and kg to one decimal. 1 cup → 235 ml, 1 tbsp → 15 ml.
    public static func toMetricForDisplay(quantity: Double, unit: String) -> Converted? {
        guard let converted = toMetric(quantity: quantity, unit: unit) else { return nil }
        return Converted(quantity: roundedForDisplay(converted.quantity, unit: converted.unit), unit: converted.unit)
    }

    public static func roundedForDisplay(_ value: Double, unit: String) -> Double {
        switch unit.lowercased() {
        case "ml", "g":
            if value >= 100 { return (value / 5).rounded() * 5 }
            return max(1, value.rounded())
        case "l", "kg":
            return (value * 10).rounded() / 10
        default:
            return value
        }
    }
}
