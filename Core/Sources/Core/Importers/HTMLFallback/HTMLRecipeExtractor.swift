import Foundation

/// Reads a recipe out of a web page that has no schema.org Recipe JSON-LD
/// (the JSON-LD importer always runs first). Order of attempts:
///
/// 1. schema.org microdata (`itemprop="recipeIngredient"` / `recipeInstructions`).
/// 2. Heading cues — "Ingredients", "Instructions/Directions/Method/Procedure",
///    "Full Recipe" — first inside a recognised recipe card (WPRM, Tasty,
///    Mediavine…), then in the page minus its chrome (nav, header, footer,
///    sidebars, comments, share bars, related posts, author bio, cookie
///    banners), then the whole page. Works with `<ul>/<ol>` lists and with
///    plain `<p>`/`<br>` lines ("Ingredients :" … "Method :" …).
/// 3. With no cues: the longest run of ingredient-looking lines followed by
///    step-looking lines.
///
/// Intro paragraphs become the summary, "Notes"/"Tips" text and closing
/// commentary become notes — never steps. Returns nil when no credible
/// recipe (≥ 2 ingredients and ≥ 1 step) is found.
public enum HTMLRecipeExtractor {
    /// The page's visible text with page chrome (nav, header, footer, sidebars,
    /// comments, share bars, related posts, author bio, cookie banners)
    /// removed, one block per line: the input for the last-resort plain-text
    /// import when no recipe region could be found.
    public static func visibleText(fromHTML html: String) -> String {
        HTMLLineReader.read(html).lines
            .filter { !$0.isJunk && !RecipeLineClassifier.isJunk($0.text) }
            .map(\.text)
            .joined(separator: "\n")
    }

    public static func extract(fromHTML html: String, sourceURL: URL?) -> RecipeDraft? {
        let page = HTMLLineReader.read(html)
        let nonJunk = page.lines.filter { !$0.isJunk && !RecipeLineClassifier.isJunk($0.text) }
        let card = nonJunk.filter(\.inRecipeCard)

        var parsed = fromMicrodata(page.lines)
        if parsed == nil {
            for lines in [card, nonJunk, page.lines.filter { !RecipeLineClassifier.isJunk($0.text) }] where !lines.isEmpty {
                if let result = fromCues(lines) {
                    parsed = result
                    break
                }
            }
        }
        if parsed == nil { parsed = fromRuns(nonJunk) }
        guard var result = parsed else { return nil }
        if result.summary == nil, let description = page.ogDescription, description.count >= 40 {
            result.summary = description
        }
        let meta = Meta.scan(nonJunk.map(\.text) + result.cueServings.map { ["Servings: \($0)"] }.orEmpty)
        return result.draft(title: bestTitle(page, sourceURL: sourceURL), sourceURL: sourceURL, meta: meta)
    }

    // MARK: - Result

    struct Parsed {
        var ingredients: [(text: String, section: String?)] = []
        var steps: [(text: String, section: String?)] = []
        var summary: String?
        var notes: [String] = []
        var cueServings: Int?

        var isCredible: Bool { ingredients.count >= 2 && !steps.isEmpty }

        func draft(title: String, sourceURL: URL?, meta: Meta) -> RecipeDraft {
            let parser = IngredientParser()
            let timers = TimerExtractor()
            let ingredientDrafts = ingredients.enumerated().map { index, entry -> IngredientDraft in
                var draft = parser.parse(RecipeLineClassifier.normalizedIngredientText(entry.text), order: index)
                draft.section = entry.section
                return draft
            }
            let stepDrafts = steps.enumerated().map { index, entry in
                StepDraft(order: index, text: entry.text, section: entry.section, timers: timers.extractTimers(from: entry.text))
            }
            return RecipeDraft(
                title: title,
                summary: summary,
                sourceURL: sourceURL,
                sourceName: sourceURL?.host,
                servings: meta.servings,
                prepMinutes: meta.prep,
                cookMinutes: meta.cook,
                totalMinutes: meta.total,
                ingredients: ingredientDrafts,
                steps: stepDrafts,
                notes: notes.isEmpty ? nil : notes.joined(separator: "\n")
            )
        }
    }

    // MARK: - 1. Microdata

    static func fromMicrodata(_ lines: [HTMLLine]) -> Parsed? {
        var parsed = Parsed()
        parsed.ingredients = lines.filter { $0.microdata == .ingredient }.map { ($0.text, nil) }
        parsed.steps = lines.filter { $0.microdata == .instruction && !RecipeLineClassifier.isMeta($0.text) }
            .map { (stripStepNumber($0.text), nil) }
        return parsed.isCredible ? parsed : nil
    }

    // MARK: - 2. Heading cues

    enum Cue: Equatable {
        case ingredients(section: String?, servings: Int?, inline: String?)
        case instructions(inline: String?)
        case fullRecipe
        case end(startsNotes: Bool)
    }

    private static let ingredientCuePattern = try! NSRegularExpression(
        pattern: #"^(ingredients?|ingredient list|what you(?:'|’)ll need|you(?:'|’)ll need|you will need|what you need|shopping list)\b(.*)$"#,
        options: [.caseInsensitive]
    )
    private static let instructionCuePattern = try! NSRegularExpression(
        pattern: #"^(instructions?|directions?|method|steps|preparation|procedure|how to make(?: it| them| this)?|cooking (?:instructions|directions|method)|to make it)\b(.*)$"#,
        options: [.caseInsensitive]
    )
    private static let fullRecipePattern = try! NSRegularExpression(
        pattern: #"^(full recipe|the recipe|recipe|get the recipe|printable recipe)\s*[:\-–]?\s*$"#,
        options: [.caseInsensitive]
    )
    private static let endCuePattern = try! NSRegularExpression(
        pattern: #"^(notes?|recipe notes|cook(?:'|’)?s notes|tips?|tips and tricks|notes,? tips(?:,? and variations)?|nutrition|nutrition (?:facts|information|info)|storage|storing|how to store|serving suggestions|variations?|substitutions|faqs?|frequently asked questions|conclusion|why this recipe works|why you(?:'|’)ll love|you may also like|related|more recipes|recent recipes|comments?|leave a (?:comment|reply)|share this|about the author|verdict|video|reviews?)\b"#,
        options: [.caseInsensitive]
    )
    private static let notesCuePattern = try! NSRegularExpression(
        pattern: #"^(notes?|recipe notes|cook(?:'|’)?s notes|tips?|tips and tricks|notes,? tips|variations?|substitutions|storage|storing|how to store)\b"#,
        options: [.caseInsensitive]
    )
    private static let servingsInText = try! NSRegularExpression(
        pattern: #"(?:serves|servings?|for)\s*:?\s*(\d{1,2})\b"#, options: [.caseInsensitive]
    )

    static func cue(for line: HTMLLine) -> Cue? {
        let text = line.text
        guard text.count <= 220, !RecipeLineClassifier.isMeta(text) else { return nil }
        let words = RecipeLineClassifier.wordCount(text)
        let headingish = line.isHeading || line.isBold || text.hasSuffix(":") || text.hasSuffix(";") || words <= 4
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)

        if let match = ingredientCuePattern.firstMatch(in: text, range: full) {
            let rest = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: CharacterSet(charactersIn: " :;-–").union(.whitespaces))
            if rest.isEmpty { return headingish ? .ingredients(section: nil, servings: nil, inline: nil) : nil }
            if let colon = text.firstIndex(where: { $0 == ":" || $0 == ";" }) {
                let after = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if after.count >= 15 { return .ingredients(section: nil, servings: nil, inline: after) }
            }
            if headingish, words <= 9, rest.lowercased().hasPrefix("for ") || rest.hasPrefix("(") {
                var section = rest
                var servings: Int?
                let sns = section as NSString
                if let s = servingsInText.firstMatch(in: section, range: NSRange(location: 0, length: sns.length)),
                   section.lowercased().contains("serv") {
                    servings = Int(sns.substring(with: s.range(at: 1)))
                }
                section = section.replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression)
                section = section.replacingOccurrences(of: #"(?i)^for\s+(the\s+)?"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: " :;").union(.whitespaces))
                return .ingredients(section: section.isEmpty ? nil : section, servings: servings, inline: nil)
            }
            return nil
        }
        if let match = instructionCuePattern.firstMatch(in: text, range: full) {
            let rest = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: CharacterSet(charactersIn: " :;-–").union(.whitespaces))
            if rest.isEmpty { return headingish ? .instructions(inline: nil) : nil }
            if let colon = text.firstIndex(where: { $0 == ":" || $0 == ";" }) {
                let after = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if after.count >= 15 { return .instructions(inline: after) }
            }
            return nil
        }
        if headingish, fullRecipePattern.firstMatch(in: text, range: full) != nil { return .fullRecipe }
        if headingish, words <= 8, endCuePattern.firstMatch(in: text, range: full) != nil {
            return .end(startsNotes: notesCuePattern.firstMatch(in: text, range: full) != nil)
        }
        return nil
    }

    private static let sectionLabelPattern = try! NSRegularExpression(
        pattern: #"^(for (the )?\S+|to make|make the|other ingredients|vegetables|sauce|garnish|toppings?|dressing|marinade|filling|dough|crust|batter|glaze|frosting|icing|spice (mix|paste|blend)|seasoning|curry paste|chilli paste|chili paste|part \d+|step \d+|stage \d+)\b"#,
        options: [.caseInsensitive]
    )

    static func isSectionLabel(_ line: HTMLLine) -> Bool {
        let text = line.text
        let words = RecipeLineClassifier.wordCount(text)
        guard words <= 8, !text.hasSuffix("."), !RecipeLineClassifier.isMeta(text) else { return false }
        if RecipeLineClassifier.matches(quantityStart, text) { return false }
        if line.isHeading || line.isBold || text.hasSuffix(":") { return true }
        return words <= 6 && RecipeLineClassifier.matches(sectionLabelPattern, text)
    }

    private static let quantityStart = try! NSRegularExpression(pattern: #"^[\d¼½¾⅓⅔⅛]"#)

    static func label(_ text: String) -> String? {
        let cleaned = text
            .replacingOccurrences(of: #"(?i)^for\s+(the\s+)?"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " :;-–").union(.whitespaces))
        guard !cleaned.isEmpty else { return nil }
        return cleaned.prefix(1).uppercased() + cleaned.dropFirst()
    }

    private static func isFullyParenthetical(_ text: String) -> Bool {
        text.hasPrefix("(") && text.hasSuffix(")")
    }

    static func stripStepNumber(_ text: String) -> String {
        text.replacingOccurrences(of: #"^(?i:step\s*)?\d{1,2}\s*[.):\-–]\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func isIngredientsCue(_ cue: Cue?) -> Bool {
        if case .ingredients = cue { return true }
        return false
    }

    private static func isInstructionsCue(_ cue: Cue?) -> Bool {
        if case .instructions = cue { return true }
        return false
    }

    static func fromCues(_ lines: [HTMLLine]) -> Parsed? {
        let cues = lines.map(cue(for:))
        guard let ingredientIndex = cues.firstIndex(where: isIngredientsCue) else {
            return nil
        }
        var parsed = Parsed()
        var section: String?
        if case .ingredients(let cueSection, let servings, let inline) = cues[ingredientIndex] {
            section = cueSection
            parsed.cueServings = servings
            if let inline { parsed.ingredients = splitInlineList(inline).map { ($0, nil) } }
        }

        // Intro paragraphs before the recipe → summary (never steps).
        let intro = lines[..<ingredientIndex].filter { line in
            line.kind == .text && line.text.count >= 60 && cue(for: line) == nil
                && !RecipeLineClassifier.isMeta(line.text) && !RecipeLineClassifier.isJunk(line.text)
                && line.text.filter({ $0 == "|" }).count < 2
        }
        if !intro.isEmpty { parsed.summary = intro.prefix(2).map(\.text).joined(separator: "\n\n") }

        let instructionIndex = cues.indices.first { $0 > ingredientIndex && isInstructionsCue(cues[$0]) }
        let regionEnd = instructionIndex ?? lines.endIndex
        let region = (ingredientIndex + 1)..<regionEnd
        let useLists = region.filter { lines[$0].isListItem }.count >= 2
        var stepsStart: Int?

        for index in region {
            let line = lines[index]
            let text = line.text
            if RecipeLineClassifier.isMeta(text) || RecipeLineClassifier.isJunk(text) { continue }
            if let c = cues[index] {
                if case .ingredients(let cueSection, let servings, _) = c {
                    section = cueSection ?? section
                    parsed.cueServings = parsed.cueServings ?? servings
                    continue
                }
                if case .end = c { stepsStart = instructionIndex == nil ? nil : stepsStart; break }
                continue
            }
            if useLists {
                if line.isListItem {
                    parsed.ingredients.append((text, section))
                } else if isSectionLabel(line) {
                    section = label(text)
                } else if instructionIndex == nil, !parsed.ingredients.isEmpty,
                          line.isHeading || RecipeLineClassifier.isStepLike(text) {
                    stepsStart = index
                    break
                }
                continue
            }
            // Plain lines.
            if isFullyParenthetical(text) { continue }
            if instructionIndex == nil, !parsed.ingredients.isEmpty,
               RecipeLineClassifier.isStepLike(text), !RecipeLineClassifier.isIngredientLike(text) {
                stepsStart = index
                break
            }
            if RecipeLineClassifier.isIngredientLike(text) {
                parsed.ingredients.append((text, section))
            } else if isSectionLabel(line) {
                section = label(text)
            } else if instructionIndex != nil, !RecipeLineClassifier.isNoteLike(text),
                      !(text.hasSuffix(".") && RecipeLineClassifier.wordCount(text) >= 12),
                      RecipeLineClassifier.wordCount(text) <= 40 {
                // Between the two headings, anything that isn't a sentence is an ingredient.
                parsed.ingredients.append((text, section))
            }
        }

        // Steps.
        var start = stepsStart ?? instructionIndex.map { $0 + 1 } ?? lines.endIndex
        if let instructionIndex, case .instructions(let inline?) = cues[instructionIndex] {
            parsed.steps.append((inline, nil))
            start = instructionIndex + 1
        }
        let cueLevel = instructionIndex.flatMap { lines[$0].headingLevel }
        let firstContent = (start..<lines.endIndex).first { !RecipeLineClassifier.isMeta(lines[$0].text) }
        let stepLists = firstContent.map { lines[$0].isListItem } ?? false
        var stepSection: String?
        var notesMode = false

        stepLoop: for index in start..<lines.endIndex {
            let line = lines[index]
            let text = line.text
            if RecipeLineClassifier.isMeta(text) { continue }
            if RecipeLineClassifier.isJunk(text) {
                if parsed.steps.isEmpty { continue } else { break }
            }
            if let c = cues[index] {
                switch c {
                case .end(let startsNotes):
                    if startsNotes, !parsed.steps.isEmpty { notesMode = true; continue }
                    if parsed.steps.isEmpty { continue }
                    break stepLoop
                case .ingredients:
                    if parsed.steps.isEmpty { continue }
                    break stepLoop
                case .instructions, .fullRecipe:
                    continue
                }
            }
            if notesMode {
                if line.isHeading || parsed.notes.count >= 8 { break }
                parsed.notes.append(text)
                continue
            }
            if let level = line.headingLevel, !parsed.steps.isEmpty, !isSectionLabel(line) || (cueLevel.map { level <= $0 } ?? false) {
                break
            }
            if stepLists {
                if line.isListItem {
                    parsed.steps.append((stripStepNumber(text), stepSection))
                } else if isSectionLabel(line) {
                    stepSection = label(text)
                } else if !parsed.steps.isEmpty {
                    break
                }
            } else {
                if isSectionLabel(line), RecipeLineClassifier.wordCount(text) <= 6 {
                    stepSection = label(text)
                    continue
                }
                if RecipeLineClassifier.isNoteLike(text), !parsed.steps.isEmpty {
                    notesMode = true
                    parsed.notes.append(text)
                    continue
                }
                if line.isHeading, !parsed.steps.isEmpty { break }
                if RecipeLineClassifier.isStepLike(text) || (text.count >= 25 && !RecipeLineClassifier.isIngredientLike(text)) {
                    parsed.steps.append((stripStepNumber(text), stepSection))
                }
            }
            if parsed.steps.count >= 40 { break }
        }
        return parsed.isCredible ? parsed : nil
    }

    private static func splitInlineList(_ text: String) -> [String] {
        text.replacingOccurrences(of: #",?\s+and\s+(?=[^,]*$)"#, with: ", ", options: .regularExpression)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .").union(.whitespaces)) }
            .filter { !$0.isEmpty }
    }

    // MARK: - 3. Runs (no cues at all)

    static func fromRuns(_ lines: [HTMLLine]) -> Parsed? {
        var best: Range<Int>?
        var runStart: Int?
        for index in 0...lines.count {
            let isIngredient = index < lines.count && RecipeLineClassifier.isIngredientLike(lines[index].text)
            if isIngredient {
                if runStart == nil { runStart = index }
            } else if let s = runStart {
                if index - s >= 3, (best.map { index - s > $0.count } ?? true) { best = s..<index }
                runStart = nil
            }
        }
        guard let run = best else { return nil }
        var parsed = Parsed()
        parsed.ingredients = run.map { (lines[$0].text, nil) }
        for index in run.upperBound..<lines.count {
            let text = lines[index].text
            if RecipeLineClassifier.isMeta(text) { continue }
            if RecipeLineClassifier.isNoteLike(text) || (lines[index].isHeading && !parsed.steps.isEmpty) { break }
            if RecipeLineClassifier.isStepLike(text) {
                parsed.steps.append((stripStepNumber(text), nil))
            } else if !parsed.steps.isEmpty || index - run.upperBound > 2 {
                break
            }
        }
        return parsed.isCredible ? parsed : nil
    }

    // MARK: - Title

    static func bestTitle(_ page: HTMLLineReader.Page, sourceURL: URL?) -> String {
        let heading = page.lines.first { $0.headingLevel == 1 && !$0.isJunk }?.text
        let candidates = [heading, page.ogTitle, page.lines.first { $0.headingLevel == 1 }?.text, page.documentTitle]
        for candidate in candidates.compactMap({ $0 }) {
            let cleaned = cleanTitle(candidate, host: sourceURL?.host)
            if !cleaned.isEmpty { return cleaned }
        }
        return "Untitled Recipe"
    }

    static func cleanTitle(_ raw: String, host: String?) -> String {
        var title = raw.replacingOccurrences(of: #"^(?i:cookbook):"#, with: "", options: .regularExpression)
        let hostLetters = (host ?? "").lowercased()
            .replacingOccurrences(of: #"^(www|m)\."#, with: "", options: .regularExpression)
            .split(separator: ".").first.map { $0.filter(\.isLetter) } ?? ""
        let parts = title.components(separatedBy: CharacterSet(charactersIn: "|–—")).flatMap { $0.components(separatedBy: " - ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { part in
                let letters = part.lowercased().filter(\.isLetter)
                if letters.isEmpty { return false }
                if !hostLetters.isEmpty, letters == hostLetters || hostLetters.contains(letters) && letters.count >= 5 { return false }
                if ["recipe", "recipes"].contains(letters) { return false }
                if part.lowercased().contains("wikibooks") || part.lowercased().contains("wikipedia") { return false }
                return true
            }
        if let first = parts.first { title = first }
        // "rainbowdiary: Recipe - …" style blog prefixes.
        if let colon = title.firstIndex(of: ":"), !hostLetters.isEmpty,
           title[..<colon].lowercased().filter(\.isLetter) == hostLetters.prefix(title[..<colon].filter(\.isLetter).count) {
            title = String(title[title.index(after: colon)...])
        }
        return RecipeTitleCleaner.clean(title.trimmingCharacters(in: .whitespaces))
    }

    // MARK: - Meta

    struct Meta {
        var prep: Int?
        var cook: Int?
        var total: Int?
        var servings: Int?

        private static func minutes(after label: String, in text: String) -> Int? {
            let pattern = label + #"\s*(?:time)?\s*[:\-–]?\s*((?:\d+\s*(?:hours?|hrs?|h)\s*)?(?:\d+\s*(?:minutes?|mins?|m)\b)?)"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            let ns = text as NSString
            guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
                  match.range(at: 1).length > 0 else { return nil }
            let value = ns.substring(with: match.range(at: 1)).lowercased()
            var total = 0
            if let h = value.range(of: #"(\d+)\s*(hours?|hrs?|h)"#, options: .regularExpression) {
                total += (Int(value[h].filter(\.isNumber)) ?? 0) * 60
            }
            if let m = value.range(of: #"(\d+)\s*(minutes?|mins?|m)\b"#, options: .regularExpression) {
                total += Int(value[m].filter(\.isNumber)) ?? 0
            }
            return total > 0 ? total : nil
        }

        static func scan(_ lines: [String]) -> Meta {
            var meta = Meta()
            for line in lines where RecipeLineClassifier.isMeta(line) || line.contains("|") {
                meta.prep = meta.prep ?? minutes(after: #"prep(?:aration)?"#, in: line)
                meta.cook = meta.cook ?? minutes(after: #"(?<!total )cook(?:ing)?"#, in: line)
                meta.total = meta.total ?? minutes(after: #"total"#, in: line)
                if meta.servings == nil,
                   let range = line.range(of: #"(?i)(servings?|serves|yield|makes)\s*:?\s*(\d{1,3})"#, options: .regularExpression) {
                    meta.servings = Int(line[range].filter(\.isNumber))
                }
            }
            return meta
        }
    }
}

private extension Optional where Wrapped == [String] {
    var orEmpty: [String] { self ?? [] }
}
