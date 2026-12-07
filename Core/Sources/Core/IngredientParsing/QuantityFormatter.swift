import Foundation

/// Display text for an ingredient quantity. Kitchen measures read as
/// fractions ("¾ cup", "1½ cups"), not rounded decimals: "%.1f" showed ¾ cup
/// as "0.8 cup" and ⅓ cup as "0.3 cup". Values that aren't close to a common
/// fraction (e.g. scaled servings, metric l/kg) fall back to up to two
/// decimals with trailing zeros trimmed.
public enum QuantityFormatter {
    private static let fractions: [(value: Double, glyph: String)] = [
        (1.0 / 8, "⅛"), (1.0 / 4, "¼"), (1.0 / 3, "⅓"), (3.0 / 8, "⅜"),
        (1.0 / 2, "½"), (5.0 / 8, "⅝"), (2.0 / 3, "⅔"), (3.0 / 4, "¾"), (7.0 / 8, "⅞"),
    ]

    /// - Parameter useFractions: `false` for metric units (ml, g, l, kg),
    ///   which read as decimals.
    public static func string(for value: Double, useFractions: Bool = true) -> String {
        guard value.isFinite, value > 0 else { return value == 0 ? "0" : decimal(value) }
        let whole = value.rounded(.down)
        let remainder = value - whole
        if remainder < 0.01 { return String(Int(whole)) }
        if remainder > 0.99 { return String(Int(whole) + 1) }
        if useFractions,
           let match = fractions.first(where: { abs($0.value - remainder) < 0.02 }) {
            return whole == 0 ? match.glyph : "\(Int(whole))\(match.glyph)"
        }
        return decimal(value)
    }

    private static func decimal(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// Units that read as decimals rather than fractions.
    public static func isMetric(_ unit: String?) -> Bool {
        guard let unit = unit?.lowercased() else { return false }
        return ["ml", "l", "g", "kg", "cl", "dl", "mg"].contains(unit)
    }
}
