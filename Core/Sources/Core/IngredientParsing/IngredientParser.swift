import Foundation

/// Deterministic first pass over an ingredient line, per spec §5.2:
/// "2 cups yellow onion, diced (about 1 large)" →
/// quantity 2, unit "cup", item "yellow onion", prep "diced", note "about 1 large".
///
/// Every result carries a `confidence`; the app routes low-confidence lines
/// through an LLM fallback (`IngredientDraft.needsFallback`) rather than
/// Core embedding a network client.
public struct IngredientParser: Sendable {
    public init() {}

    /// One quantity token: "1 1/2", "1-1/2" (hyphenated mixed number), "1/2",
    /// "1.5", "1½", "½", "2".
    private static let numberToken =
        #"(?:\d+\s+\d+\/\d+|\d+-\d+\/\d+|\d+\/\d+|\d+\.\d+|\d+\s?[¼½¾⅓⅔⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞]|[¼½¾⅓⅔⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞]|\d+)"#

    private static let quantityPattern = "^" + numberToken

    /// "2-3", "2 to 3", "1/2-1", "1 1/2 – 2", "½-1". Either end may be a
    /// fraction. A hyphenated mixed number ("1-1/2") is not a range; it's
    /// checked first (`hyphenMixedPattern`).
    private static let rangePattern =
        "^(" + numberToken + #")\s*(?:-|–|to)\s*("# + numberToken + #")(?=\s|[A-Za-z]|$)"#

    /// "1-1/2 cups": whole number, hyphen, proper fraction.
    private static let hyphenMixedPattern = #"^\d+-\d+\/\d+(?=\s|[A-Za-z]|$)"#

    /// Two-word units, matched before single words ("fl oz milk" must not
    /// read as unit nil, item "fl oz milk").
    private static let multiWordUnitPattern =
        #"^(?:fl\.?\s*oz\.?|fluid\s+ounces?|fluid\s+oz\.?)(?=\s|$)"#

    private static let noteParenthesesPattern = #"\(([^)]*)\)"#

    private static let leadingWordPattern = #"^([A-Za-z]+\.?)"#

    public func parse(_ rawText: String, order: Int = 0) -> IngredientDraft {
        let originalText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        var working = originalText

        var note: String?
        if let noteRange = working.range(of: Self.noteParenthesesPattern, options: .regularExpression) {
            note = String(working[noteRange])
                .trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                .trimmingCharacters(in: .whitespaces)
            working.removeSubrange(noteRange)
            working = collapseWhitespace(working)
        }

        var quantity: Double?
        if let mixedRange = working.range(of: Self.hyphenMixedPattern, options: .regularExpression),
           let value = Self.parseQuantity(String(working[mixedRange])), value.truncatingRemainder(dividingBy: 1) != 0 {
            // CK-04: "1-1/2 cups flour" is 1½ cups, not 1 of "-1/2 cups flour".
            quantity = value
            working.removeSubrange(mixedRange)
            working = working.trimmingCharacters(in: .whitespaces)
        } else if let match = Self.firstMatch(Self.rangeRegex, in: working),
                  let lowRange = Range(match.range(at: 1), in: working),
                  let highRange = Range(match.range(at: 2), in: working),
                  let fullRange = Range(match.range, in: working),
                  let low = Self.parseQuantity(String(working[lowRange])),
                  let high = Self.parseQuantity(String(working[highRange])),
                  high >= low {
            // "2-3 tbsp honey" / "1/2-1 cup sugar": keep the low end as the
            // quantity (the original text, which has the range, is kept too).
            quantity = low
            working.removeSubrange(fullRange)
            working = working.trimmingCharacters(in: .whitespaces)
        } else if let quantityRange = working.range(of: Self.quantityPattern, options: .regularExpression) {
            quantity = Self.parseQuantity(String(working[quantityRange]))
            working.removeSubrange(quantityRange)
            working = working.trimmingCharacters(in: .whitespaces)
        }

        var unit: String?
        if let multiRange = working.range(of: Self.multiWordUnitPattern, options: [.regularExpression, .caseInsensitive]) {
            unit = "fl oz"
            working.removeSubrange(multiRange)
            working = working.trimmingCharacters(in: .whitespaces)
        } else if let wordRange = working.range(of: Self.leadingWordPattern, options: .regularExpression) {
            let candidate = String(working[wordRange])
            // A one- or two-letter unit ("T", "c", "g") must stand alone:
            // "2 T-bone steaks" is not 2 tbsp of "-bone steaks".
            let bare = candidate.hasSuffix(".") ? String(candidate.dropLast()) : candidate
            let next = working[wordRange.upperBound...].first
            let standsAlone = bare.count > 2 || candidate.hasSuffix(".") || next == nil || next!.isWhitespace || next == ","
            if standsAlone, let canonical = UnitDictionary.canonicalUnit(for: candidate) {
                unit = canonical
                working.removeSubrange(wordRange)
                working = working.trimmingCharacters(in: .whitespaces)
            }
        }

        if unit != nil, let ofRange = working.range(of: #"^of\s+"#, options: [.regularExpression, .caseInsensitive]) {
            working.removeSubrange(ofRange)
        }
        working = working.trimmingCharacters(in: CharacterSet(charactersIn: ", "))

        let parts = working.components(separatedBy: ",")
        let item = parts.first?.trimmingCharacters(in: .whitespaces) ?? ""
        var prep: String?
        if parts.count > 1 {
            let joined = parts.dropFirst().joined(separator: ",").trimmingCharacters(in: .whitespaces)
            prep = joined.isEmpty ? nil : joined
        }

        let confidence: Double
        if item.isEmpty {
            confidence = 0.0
        } else if quantity == nil {
            confidence = 0.6 // could be legitimate ("Salt to taste") or a parse miss
        } else if unit == nil {
            confidence = 0.8 // e.g. "2 large eggs" — count noun, no unit word
        } else {
            confidence = 1.0
        }

        return IngredientDraft(
            order: order,
            originalText: originalText,
            quantity: quantity,
            unit: unit,
            item: item,
            prep: prep,
            note: note,
            confidence: confidence
        )
    }

    private static let rangeRegex = try! NSRegularExpression(pattern: rangePattern, options: [.caseInsensitive])

    private static func firstMatch(_ regex: NSRegularExpression, in text: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }

    /// `FractionParser` plus the hyphenated mixed number "1-1/2".
    static func parseQuantity(_ token: String) -> Double? {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        if trimmed.range(of: #"^\d+-\d+\/\d+$"#, options: .regularExpression) != nil {
            return FractionParser.parseValue(trimmed.replacingOccurrences(of: "-", with: " "))
        }
        return FractionParser.parseValue(trimmed)
    }

    private func collapseWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
