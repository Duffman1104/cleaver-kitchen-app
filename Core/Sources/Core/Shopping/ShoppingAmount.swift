import Foundation

/// CK-05: adds shopping-list amounts without mixing units.
///
/// - Amounts with no unit ("1 onion") are their own kind and never add to a
///   measured amount ("1 cup onion").
/// - Units in the same family convert before adding: tsp/tbsp/fl oz/cup/pt/
///   qt/gal, oz/lb, ml/l, g/kg. The total is shown in the largest unit used.
/// - Anything that still can't be combined is kept side by side, so nothing
///   is dropped: "1 onion" + "1 cup onion" → quantity nil, unit "1 + 1 cup"
///   (the list reads "1 + 1 cup onion"). Storing the text in `unit` keeps the
///   synced `ShoppingItem` / shared-list schema unchanged.
public enum ShoppingAmount {
    public struct Term: Equatable, Sendable {
        public var quantity: Double
        public var unit: String?

        public init(quantity: Double, unit: String?) {
            self.quantity = quantity
            self.unit = unit
        }
    }

    static let separator = " + "

    /// Size of each unit in its family's smallest unit.
    private static let families: [[String: Double]] = [
        ["tsp": 1, "tbsp": 3, "fl oz": 6, "cup": 48, "pt": 96, "qt": 192, "gal": 768],
        ["oz": 1, "lb": 16],
        ["ml": 1, "l": 1000],
        ["g": 1, "kg": 1000],
    ]

    private static func family(of unit: String?) -> Int? {
        guard let unit = unit?.lowercased() else { return nil }
        return families.firstIndex { $0[unit] != nil }
    }

    /// The stored (quantity, unit) pair as terms. A nil quantity with a unit
    /// that holds "1 + 1 cup" is a previously kept side-by-side amount.
    public static func terms(quantity: Double?, unit: String?) -> [Term] {
        if let quantity { return [Term(quantity: quantity, unit: normalizedUnit(unit))] }
        guard let unit, unit.contains(separator) || unit.first?.isNumber == true || FractionParser.glyphValues[unit.first ?? " "] != nil else { return [] }
        return unit.components(separatedBy: separator).compactMap(parseTerm)
    }

    private static func normalizedUnit(_ unit: String?) -> String? {
        guard let trimmed = unit?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func parseTerm(_ text: String) -> Term? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        // Number is everything up to the first space; the rest is the unit.
        let numberEnd = trimmed.firstIndex(of: " ") ?? trimmed.endIndex
        guard let value = FractionParser.parseValue(String(trimmed[..<numberEnd])) else { return nil }
        let rest = String(trimmed[numberEnd...]).trimmingCharacters(in: .whitespaces)
        return Term(quantity: value, unit: rest.isEmpty ? nil : rest)
    }

    /// Adds terms: same unit (or no unit) adds directly, same family converts.
    public static func combine(_ input: [Term]) -> [Term] {
        var result: [Term] = []
        for term in input {
            if let index = result.firstIndex(where: { canAdd($0.unit, term.unit) }) {
                result[index] = add(result[index], term)
            } else {
                result.append(term)
            }
        }
        return result
    }

    private static func canAdd(_ a: String?, _ b: String?) -> Bool {
        if a?.lowercased() == b?.lowercased() { return true }
        guard let fa = family(of: a), let fb = family(of: b) else { return false }
        return fa == fb
    }

    private static func add(_ a: Term, _ b: Term) -> Term {
        guard a.unit?.lowercased() != b.unit?.lowercased(),
              let index = family(of: a.unit),
              let unitA = a.unit?.lowercased(), let unitB = b.unit?.lowercased(),
              let sizeA = families[index][unitA], let sizeB = families[index][unitB] else {
            return Term(quantity: a.quantity + b.quantity, unit: a.unit)
        }
        let total = a.quantity * sizeA + b.quantity * sizeB
        let (unit, size) = sizeA >= sizeB ? (a.unit, sizeA) : (b.unit, sizeB)
        return Term(quantity: total / size, unit: unit)
    }

    /// Back to the stored (quantity, unit) pair.
    public static func stored(_ terms: [Term]) -> (quantity: Double?, unit: String?) {
        switch terms.count {
        case 0: return (nil, nil)
        case 1: return (terms[0].quantity, terms[0].unit)
        default:
            let text = terms.map { term -> String in
                let number = QuantityFormatter.string(for: term.quantity, useFractions: !QuantityFormatter.isMetric(term.unit))
                return term.unit.map { "\(number) \($0)" } ?? number
            }.joined(separator: separator)
            return (nil, text)
        }
    }

    /// Convenience: existing stored amount plus one more.
    public static func adding(quantity: Double?, unit: String?, to existingQuantity: Double?, existingUnit: String?) -> (quantity: Double?, unit: String?) {
        let all = terms(quantity: existingQuantity, unit: existingUnit) + terms(quantity: quantity, unit: unit)
        return stored(combine(all))
    }
}
