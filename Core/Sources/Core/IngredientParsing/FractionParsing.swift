import Foundation

/// Converts a quantity token — "2", "1.5", "1/2", "1 1/2", "½", "1½" — into
/// a `Double`. Handles the unicode vulgar-fraction glyphs recipe sites use
/// as often as ASCII "1/2".
enum FractionParser {
    static let glyphValues: [Character: Double] = [
        "¼": 0.25, "½": 0.5, "¾": 0.75,
        "⅓": 1.0 / 3.0, "⅔": 2.0 / 3.0,
        "⅕": 0.2, "⅖": 0.4, "⅗": 0.6, "⅘": 0.8,
        "⅙": 1.0 / 6.0, "⅚": 5.0 / 6.0,
        "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875,
    ]

    static func parseValue(_ rawToken: String) -> Double? {
        let token = rawToken.trimmingCharacters(in: .whitespaces)
        guard !token.isEmpty else { return nil }

        // Mixed number: whole part separated by whitespace from a fraction,
        // e.g. "1 1/2" or "1 ½".
        if let spaceIndex = token.firstIndex(where: { $0.isWhitespace }) {
            let wholeToken = String(token[token.startIndex..<spaceIndex])
            let fractionToken = String(token[token.index(after: spaceIndex)...]).trimmingCharacters(in: .whitespaces)
            guard let whole = Double(wholeToken), let fraction = parseValue(fractionToken) else { return nil }
            return whole + fraction
        }

        if token.count == 1, let glyph = token.first, let value = glyphValues[glyph] {
            return value
        }

        // A digit immediately followed by a glyph, e.g. "1½", with no space.
        if let last = token.last, let glyphValue = glyphValues[last] {
            let wholeToken = String(token.dropLast())
            if wholeToken.isEmpty { return glyphValue }
            guard let whole = Double(wholeToken) else { return nil }
            return whole + glyphValue
        }

        if token.contains("/") {
            let parts = token.split(separator: "/")
            guard parts.count == 2,
                  let numerator = Double(parts[0]),
                  let denominator = Double(parts[1]),
                  denominator != 0 else { return nil }
            return numerator / denominator
        }

        return Double(token)
    }
}
