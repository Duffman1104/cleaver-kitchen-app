import Foundation

/// Extracts recipes from a fetched web page's `application/ld+json`
/// (schema.org `Recipe`) blocks — the primary import path described in
/// spec §5.1. Falls back to nothing structured; the app is responsible for
/// routing pages with no JSON-LD to the LLM extractor.
///
/// Deliberately works over loosely-typed JSON (`[String: Any]`) rather than
/// a strict `Decodable` model: real-world recipe markup is inconsistent
/// about whether fields are a string vs. an array, and whether instructions
/// are flat strings, `HowToStep`, or `HowToSection` nesting — a strict
/// decoder would reject a large fraction of real pages.
public struct JSONLDImporter: RecipeImporter {
    private let ingredientParser: IngredientParser
    private let timerExtractor: TimerExtractor

    public init(
        ingredientParser: IngredientParser = IngredientParser(),
        timerExtractor: TimerExtractor = TimerExtractor()
    ) {
        self.ingredientParser = ingredientParser
        self.timerExtractor = timerExtractor
    }

    public func `import`(from data: Data, sourceURL: URL?) throws -> [RecipeDraft] {
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw ImportError.malformedData("Page body was not decodable as text")
        }
        return try importHTML(html, sourceURL: sourceURL)
    }

    public func importHTML(_ html: String, sourceURL: URL?) throws -> [RecipeDraft] {
        var recipeObjects: [[String: Any]] = []
        for block in Self.extractJSONLDBlocks(fromHTML: html) {
            guard let json = try? JSONSerialization.jsonObject(with: block) else { continue }
            Self.collectRecipeObjects(from: json, into: &recipeObjects)
        }
        guard !recipeObjects.isEmpty else { throw ImportError.noRecipeFound }
        return recipeObjects.map { makeDraft(from: $0, sourceURL: sourceURL) }
    }

    // MARK: - Locating JSON-LD blocks

    private static let scriptTagPattern = try! NSRegularExpression(
        pattern: #"<script[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )

    static func extractJSONLDBlocks(fromHTML html: String) -> [Data] {
        let range = NSRange(html.startIndex..., in: html)
        return scriptTagPattern.matches(in: html, range: range).compactMap { match -> Data? in
            guard let r = Range(match.range(at: 1), in: html) else { return nil }
            let raw = String(html[r]).unescapingHTMLEntities()
            return raw.data(using: .utf8)
        }
    }

    /// Walks a decoded JSON-LD document (which may be a single object, an
    /// array of objects, or an object with an `@graph` array) collecting
    /// every node whose `@type` includes "Recipe".
    static func collectRecipeObjects(from node: Any, into results: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            if typeIncludes(dict["@type"], "Recipe") {
                results.append(dict)
            }
            if let graph = dict["@graph"] {
                collectRecipeObjects(from: graph, into: &results)
            }
        } else if let array = node as? [Any] {
            for element in array {
                collectRecipeObjects(from: element, into: &results)
            }
        }
    }

    private static func typeIncludes(_ typeField: Any?, _ target: String) -> Bool {
        if let s = typeField as? String { return s == target }
        if let arr = typeField as? [String] { return arr.contains(target) }
        return false
    }

    // MARK: - Mapping a Recipe node to a draft

    private func makeDraft(from object: [String: Any], sourceURL: URL?) -> RecipeDraft {
        let ingredientLines = Self.cleanedStringArray(object["recipeIngredient"] ?? object["ingredients"])
        let ingredients = ingredientLines.enumerated().map { index, line in
            ingredientParser.parse(line, order: index)
        }

        let steps = Self.flattenInstructions(object["recipeInstructions"])
            .enumerated()
            .map { index, entry -> StepDraft in
                let (text, section) = entry
                return StepDraft(
                    order: index,
                    text: text,
                    section: section,
                    timers: timerExtractor.extractTimers(from: text)
                )
            }

        let rawData = try? JSONSerialization.data(withJSONObject: object)
        let images = RecipeImageCandidates.jsonLDImages(from: object["image"])

        return RecipeDraft(
            title: Self.cleanedText(object["name"]).map(RecipeTitleCleaner.clean) ?? "Untitled Recipe",
            summary: Self.cleanedText(object["description"]),
            sourceURL: sourceURL,
            sourceName: Self.siteName(from: sourceURL),
            heroImageURL: images.first ?? Self.imageURL(from: object["image"]),
            videoURL: Self.videoURL(from: object["video"]),
            servings: Self.servings(from: object["recipeYield"]),
            prepMinutes: ISO8601Duration.minutes(from: Self.string(object["prepTime"])),
            cookMinutes: ISO8601Duration.minutes(from: Self.string(object["cookTime"])),
            totalMinutes: ISO8601Duration.minutes(from: Self.string(object["totalTime"])),
            cuisine: Self.string(object["recipeCuisine"]),
            tags: Self.keywords(object["keywords"]),
            ingredients: ingredients,
            steps: steps,
            importedRaw: rawData,
            imageCandidates: images.isEmpty ? nil : images
        )
    }

    // MARK: - Field coercion helpers

    static func string(_ any: Any?) -> String? {
        if let s = any as? String {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let n = any as? NSNumber { return n.stringValue }
        if let arr = any as? [Any] { return arr.compactMap { string($0) }.first }
        return nil
    }

    static func stringArray(_ any: Any?) -> [String] {
        if let arr = any as? [Any] {
            return arr.compactMap { string($0) }
        }
        if let s = string(any) { return [s] }
        return []
    }

    /// `string(_:)`, but for fields that are supposed to be plain text and
    /// sometimes aren't: some sites put inline HTML (`<strong>`, `<a
    /// href>`) and entities (`&nbsp;`) straight into `description` and
    /// `recipeInstructions` text even though the schema.org spec calls for
    /// plain text there — confirmed live via a real imported recipe whose
    /// step text and summary both leaked raw markup into the UI. Only used
    /// for human-read fields (name, description, ingredients, step text),
    /// never for URLs/dates/other structured values, where stripping tags
    /// or unescaping entities could corrupt otherwise-valid data.
    static func cleanedText(_ any: Any?) -> String? {
        guard let raw = string(any) else { return nil }
        let cleaned = raw.strippingHTMLTags().unescapingHTMLEntities().trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    static func cleanedStringArray(_ any: Any?) -> [String] {
        if let arr = any as? [Any] {
            return arr.compactMap { cleanedText($0) }
        }
        if let s = cleanedText(any) { return [s] }
        return []
    }

    static func keywords(_ any: Any?) -> [String] {
        if let arr = any as? [Any] {
            return TagNormalizer.normalize(arr.compactMap { string($0) })
        }
        guard let s = string(any) else { return [] }
        return TagNormalizer.normalize([s])
    }

    static func imageURL(from any: Any?) -> URL? {
        if let s = any as? String { return URL(string: s) }
        if let dict = any as? [String: Any] {
            if let url = string(dict["url"]) ?? string(dict["contentUrl"]) { return URL(string: url) }
        }
        if let arr = any as? [Any] {
            for element in arr {
                if let url = imageURL(from: element) { return url }
            }
        }
        return nil
    }

    static func videoURL(from any: Any?) -> URL? {
        guard let dict = any as? [String: Any] else {
            if let arr = any as? [Any] { return arr.compactMap { videoURL(from: $0) }.first }
            return nil
        }
        if let url = string(dict["contentUrl"]) ?? string(dict["embedUrl"]) {
            return URL(string: url)
        }
        return nil
    }

    private static let firstIntegerPattern = try! NSRegularExpression(pattern: #"\d+"#)

    static func servings(from any: Any?) -> Int? {
        guard let s = string(any) else { return nil }
        let range = NSRange(s.startIndex..., in: s)
        guard let match = firstIntegerPattern.firstMatch(in: s, range: range),
              let r = Range(match.range, in: s) else { return nil }
        return Int(s[r])
    }

    static func siteName(from url: URL?) -> String? {
        guard var host = url?.host else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// Flattens `recipeInstructions`, which may be a plain string, an array
    /// of strings, an array of `HowToStep`, or `HowToSection`s nesting
    /// `HowToStep`s (and sites mix these freely). Returns ordered
    /// (stepText, sectionName) pairs.
    static func flattenInstructions(_ node: Any?, section: String? = nil) -> [(String, String?)] {
        guard let node else { return [] }

        if let text = node as? String {
            let lines = text
                .components(separatedBy: .newlines)
                .compactMap { cleanedText($0) }
            return lines.map { ($0, section) }
        }

        if let array = node as? [Any] {
            return array.flatMap { flattenInstructions($0, section: section) }
        }

        if let dict = node as? [String: Any] {
            let type = dict["@type"] as? String
            if type == "HowToSection" || dict["itemListElement"] != nil {
                let sectionName = cleanedText(dict["name"]) ?? section
                return flattenInstructions(dict["itemListElement"], section: sectionName)
            }
            if let text = cleanedText(dict["text"]) ?? cleanedText(dict["name"]) {
                return [(text, section)]
            }
        }

        return []
    }
}

private extension String {
    /// Removes inline HTML markup (`<strong>`, `<a href="...">`, etc.) from
    /// a field that's supposed to be plain text. Tag *content* is kept —
    /// only the `<...>` delimiters themselves are dropped — so `<a
    /// href="...">Parsley Gremolata</a>` becomes `Parsley Gremolata`, not
    /// nothing.
    func strippingHTMLTags() -> String {
        replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    }

    func unescapingHTMLEntities() -> String {
        self
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
