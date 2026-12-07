import Foundation

// MARK: - OCR layout (reading order from bounding boxes)

/// One recognized line with its box in normalized page coordinates,
/// top-left origin (0...1). The app converts Vision's bottom-left boxes.
public struct OCRLine: Equatable, Sendable {
    public var text: String
    public var minX: Double, maxX: Double, minY: Double, maxY: Double
    public init(text: String, minX: Double, maxX: Double, minY: Double, maxY: Double) {
        self.text = text; self.minX = minX; self.maxX = maxX; self.minY = minY; self.maxY = maxY
    }
    var midY: Double { (minY + maxY) / 2 }
    var midX: Double { (minX + maxX) / 2 }
    var height: Double { maxY - minY }
}

/// Puts OCR lines in reading order with a recursive XY cut on Vision's
/// boxes. Cookbooks set ingredients in two or three columns and Vision
/// returns them interleaved row by row. At each level, if a vertical gap
/// runs clear through the region (allowing for slight skew), the left part
/// is read before the right. Otherwise the region is cut into horizontal
/// bands, and neighbouring bands with the same column structure are kept
/// together, so a two-column ingredient block stays one block and
/// full-width steps below it stay separate. Short wrapped lines ("peeled if
/// desired", "leaves") join the line above in the same column. A
/// single-column page simply comes out top to bottom.
public enum OCRLayout {
    /// Horizontal slack for skewed or curved pages, in page widths.
    static let skew = 0.006
    static let minColumnGap = 0.015

    public static func orderedLines(_ input: [OCRLine]) -> [String] {
        let lines = input.filter { line in
            let t = line.text.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { return false }
            // Clipped letters from the facing page at the photo's edge ("ng", "t's").
            let atEdge = line.maxX < 0.06 || line.minX > 0.94
            return !(atEdge && t.filter(\.isLetter).count <= 3 && !t.contains(where: \.isNumber))
        }
        return read(lines, depth: 0)
    }

    static func read(_ lines: [OCRLine], depth: Int) -> [String] {
        guard lines.count > 1, depth < 12 else { return joinContinuations(lines.sorted { $0.minY < $1.minY }) }
        if let x = verticalCut(lines) {
            return read(lines.filter { $0.midX < x }, depth: depth + 1) + read(lines.filter { $0.midX >= x }, depth: depth + 1)
        }
        let groups = bandGroups(lines)
        if groups.count > 1 {
            return groups.flatMap { read($0, depth: depth + 1) }
        }
        return joinContinuations(lines.sorted { $0.minY < $1.minY })
    }

    /// The widest clear vertical gap, or nil. Needs at least two lines on
    /// each side so a stray short word doesn't make a "column".
    static func verticalCut(_ lines: [OCRLine]) -> Double? {
        let spans = lines.map { ($0.minX + skew, $0.maxX - skew) }.filter { $0.0 < $0.1 }.sorted { $0.0 < $1.0 }
        guard var reach = spans.first?.1 else { return nil }
        var best: (gap: Double, x: Double)?
        for sp in spans.dropFirst() {
            if sp.0 - reach > minColumnGap {
                let gap = sp.0 - reach, x = (sp.0 + reach) / 2
                let l = lines.filter { $0.midX < x }.count, r = lines.count - lines.filter { $0.midX < x }.count
                if l >= 2, r >= 2, best == nil || gap > best!.gap { best = (gap, x) }
            }
            reach = max(reach, sp.1)
        }
        return best?.x
    }

    /// Rows of vertically overlapping lines, merged into runs that share a
    /// column structure.
    static func bandGroups(_ lines: [OCRLine]) -> [[OCRLine]] {
        var bands: [[OCRLine]] = []
        var bottom = -1.0
        for line in lines.sorted(by: { $0.minY < $1.minY }) {
            let overlap = min(line.height, 0.02) * 0.3
            if !bands.isEmpty, line.minY < bottom - overlap { bands[bands.count - 1].append(line); bottom = max(bottom, line.maxY) }
            else { bands.append([line]); bottom = line.maxY }
        }
        var groups: [[OCRLine]] = []
        for band in bands {
            guard let g = groups.last else { groups.append(band); continue }
            let gHas = verticalCut(g) != nil || hasSideBySide(g)
            let merge = gHas ? verticalCut(g + band) != nil : verticalCut(band) == nil && !hasSideBySide(band)
            if merge { groups[groups.count - 1] += band } else { groups.append(band) }
        }
        return groups
    }

    /// Two lines in one row that don't overlap horizontally (a two-column row
    /// with fewer than four lines, so no cut yet).
    static func hasSideBySide(_ band: [OCRLine]) -> Bool {
        for a in band { for b in band where b.minX > a.maxX - skew + minColumnGap { return true } }
        return false
    }

    static func joinContinuations(_ lines: [OCRLine]) -> [String] {
        var out: [String] = []
        var prev: OCRLine?
        let heights = lines.map(\.height).sorted()
        let typical = heights.isEmpty ? 0 : heights[heights.count / 2]
        for line in lines {
            let t = line.text.trimmingCharacters(in: .whitespaces)
            // A tall blank gap (often a printed "......" rule Vision skips)
            // separates a closing tip from the last step.
            if let p = prev, typical > 0, line.minY - p.maxY > typical * 1.2, !out.isEmpty, !PhotoRecipeText.isDivider(out[out.count - 1]), !PhotoRecipeText.isDivider(t) {
                out.append("......")
            }
            if let p = prev, !out.isEmpty, PhotoRecipeText.isIngredientContinuation(t, after: out[out.count - 1]),
               line.minY - p.maxY < max(p.height, line.height) * 1.2 {
                out[out.count - 1] += " " + t
            } else {
                out.append(t)
            }
            prev = line
        }
        return out
    }
}

// MARK: - Text → recipe

/// What a recognized line is. The "Tag Lines" view lets the user change any
/// of these before the recipe is built.
public enum PhotoLineRole: String, CaseIterable, Sendable, Codable {
    case title, ingredient, step, continuation, note, meta, ignore

    public var label: String {
        switch self {
        case .title: "Title"
        case .ingredient: "Ingredient"
        case .step: "New Step"
        case .continuation: "Joins Line Above"
        case .note: "Note"
        case .meta: "Servings / Time"
        case .ignore: "Ignore"
        }
    }
}

public struct PhotoTaggedLine: Equatable, Sendable, Identifiable {
    public var id: Int
    public var text: String
    public var role: PhotoLineRole
    public init(id: Int, text: String, role: PhotoLineRole) { self.id = id; self.text = text; self.role = role }
}

/// Sorts OCR'd (or pasted) recipe text into title, ingredients, steps and
/// notes. Rules: UI words, page numbers and dividers are dropped;
/// "Ingredients" / "Directions" / "Method" headers switch section; "Serves 4"
/// and "Prep time: 15 minutes" are read as servings and times; a numbered
/// line ("1.", "2)", "Step 3") starts a step and plain lines after it join
/// that step; once steps start nothing becomes an ingredient; before that, a
/// leading amount, or a short phrase like "Freshly ground pepper", makes an
/// ingredient, and a lowercase fragment right under one ("peeled if
/// desired") continues it. Prose before the ingredients (a headnote) and
/// anything after a divider or "Tip:" at the end go to notes.
public enum PhotoRecipeText {
    static let noise: Set<String> = [
        "crop", "done", "cancel", "retake", "use photo", "edit", "share", "copy", "select all",
        "live text", "markup", "save", "back", "more", "auto", "reset", "rotate",
    ]
    static let ingredientHeaders: Set<String> = ["ingredients", "ingredient", "you will need", "you'll need"]
    static let stepHeaders: Set<String> = ["directions", "instructions", "method", "steps", "preparation", "how to make it"]
    static let noteHeaders: Set<String> = ["notes", "note", "tip", "tips", "cook's note", "cook's notes", "variations"]
    static let verbs: Set<String> = [
        "add", "arrange", "bake", "beat", "blend", "boil", "bring", "brown", "brush", "chill", "chop", "combine", "cook",
        "cover", "cut", "drain", "drizzle", "fold", "fry", "garnish", "grill", "heat", "in", "lock", "let", "mash", "melt",
        "mix", "place", "pour", "preheat", "press", "puree", "reduce", "remove", "return", "roast", "season", "select",
        "serve", "set", "simmer", "slice", "spread", "sprinkle", "stir", "strain", "taste", "toss", "transfer", "turn",
        "using", "when", "whisk", "once", "meanwhile", "use", "put", "top", "open", "release", "wash", "divide",
    ]
    static let smallTitleWords: Set<String> = ["a", "an", "and", "the", "of", "with", "in", "on", "or", "for", "to", "au", "de"]

    static let fractionMap: [Character: String] = [
        "½": "1/2", "⅓": "1/3", "⅔": "2/3", "¼": "1/4", "¾": "3/4", "⅕": "1/5", "⅖": "2/5", "⅗": "3/5",
        "⅘": "4/5", "⅙": "1/6", "⅚": "5/6", "⅛": "1/8", "⅜": "3/8", "⅝": "5/8", "⅞": "7/8",
    ]

    /// "1½ cups" → "1 1/2 cups"; "¾ cup" → "3/4 cup"; "1⁄2" (fraction slash) → "1/2".
    public static func normalizeFractions(_ s: String) -> String {
        var out = ""
        for ch in s.replacingOccurrences(of: "\u{2044}", with: "/") {
            if let f = fractionMap[ch] {
                if let last = out.last, last.isNumber { out.append(" ") }
                out += f
            } else { out.append(ch) }
        }
        return out
    }

    static func clean(_ s: String) -> String {
        normalizeFractions(s).trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    static func isNoise(_ s: String) -> Bool {
        let l = s.lowercased().trimmingCharacters(in: .whitespaces)
        if l.range(of: #"^[.\-_–—•·*~=\s]+$"#, options: .regularExpression) != nil { return true }
        let bare = l.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        if noise.contains(bare) { return true }
        if bare.range(of: #"^(page\s*)?\d{1,3}$"#, options: .regularExpression) != nil { return true }
        return bare.isEmpty
    }

    static func isDivider(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespaces).range(of: #"^[.\-_–—•·*~=\s]{3,}$"#, options: .regularExpression) != nil
    }

    static func header(_ s: String) -> PhotoLineRole? {
        let l = s.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":.- ").union(.whitespaces))
        if ingredientHeaders.contains(l) { return .ingredient }
        if stepHeaders.contains(l) { return .step }
        if noteHeaders.contains(l) { return .note }
        return nil
    }

    static let stepNumber = #"^(?:step\s*)?(\d{1,2})\s*[.):]\s*|^step\s+(\d{1,2})\s+"#

    public static func isNumberedStep(_ s: String) -> Bool {
        s.range(of: stepNumber, options: [.regularExpression, .caseInsensitive]) != nil
            && s.range(of: #"^\d+\.\d"#, options: .regularExpression) == nil
    }

    static func strippingStepNumber(_ s: String) -> String {
        guard isNumberedStep(s), let r = s.range(of: stepNumber, options: [.regularExpression, .caseInsensitive]) else { return s }
        return String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
    }

    static let quantityLead = #"^(\d+([\s\-–]*\d+/\d+|/\d+|\.\d+)?|a\s+(pinch|dash|handful)\b|pinch\b|dash\b|one\b|two\b|three\b|four\b|half\b)"#

    static func hasQuantity(_ s: String) -> Bool {
        s.range(of: quantityLead, options: [.regularExpression, .caseInsensitive]) != nil && !isNumberedStep(s)
    }

    static func words(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
    }

    static func looksLikeStep(_ s: String) -> Bool {
        let w = words(s)
        guard let first = w.first else { return false }
        if w.count >= 9 { return true }
        return verbs.contains(first) && (w.count >= 4 || s.hasSuffix("."))
    }

    static func looksLikeBareIngredient(_ s: String) -> Bool {
        let w = words(s)
        guard (1...6).contains(w.count), !s.hasSuffix("."), let first = w.first, !verbs.contains(first) else { return false }
        return true
    }

    static func isCapsTitleLine(_ s: String) -> Bool {
        let letters = s.filter(\.isLetter)
        return !letters.isEmpty && letters == letters.uppercased() && words(s).count <= 5 && !hasQuantity(s)
    }

    /// A wrapped ingredient fragment: starts lowercase, no amount, and short
    /// (or the line above ended with a comma). "Salt to taste" never is.
    public static func isIngredientContinuation(_ s: String, after previous: String) -> Bool {
        guard let c = s.first, c.isLowercase, !hasQuantity(s), !isNumberedStep(previous) else { return false }
        if s.lowercased().contains("to taste") { return false }
        if previous.hasSuffix(".") { return false }
        if previous.hasSuffix(",") || previous.hasSuffix("-") || previous.hasSuffix("(") { return true }
        return words(s).count <= 3
    }

    // MARK: Servings and times

    public struct Meta: Equatable, Sendable {
        public var servings: Int?, prep: Int?, cook: Int?, total: Int?
    }

    /// "SERVES: 4", "Makes 12", "PREP TIME: 15 minutes", "COOK TIME: about
    /// 1 hour 10 minutes", or several on one line.
    public static func meta(_ s: String) -> Meta? {
        let l = s.lowercased()
        var m = Meta()
        if let g = groups(l, #"\b(?:serves|servings|makes|yield|yields)\s*:?\s*(\d+)"#) { m.servings = Int(g[0]) }
        for (key, kp) in [("prep", \Meta.prep), ("cook", \Meta.cook), ("total", \Meta.total)] as [(String, WritableKeyPath<Meta, Int?>)] {
            if let r = l.range(of: #"\b\#(key)(?:\s*time)?\s*:?\s*"#, options: .regularExpression) {
                let rest = String(l[r.upperBound...])
                if let mins = minutes(in: rest) { m[keyPath: kp] = mins }
            }
        }
        return m == Meta() ? nil : m
    }

    static func minutes(in s: String) -> Int? {
        let head = String(s.prefix(40))
        var total = 0, found = false
        if let g = groups(head, #"^(?:about|approx\.?|approximately|~)?\s*(\d+)\s*(?:hours?|hrs?|h)\b"#) { total += (Int(g[0]) ?? 0) * 60; found = true }
        if let g = groups(head, #"^(?:about|approx\.?|approximately|~)?\s*(?:\d+\s*(?:hours?|hrs?|h)\b\s*(?:and\s*)?)?(\d+)\s*(?:minutes?|mins?|m)\b"#) { total += Int(g[0]) ?? 0; found = true }
        return found ? total : nil
    }

    static func groups(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
    }

    /// "SAUCY COCONUT AND CHICKPEA CURRY" → "Saucy Coconut and Chickpea Curry".
    public static func titleCased(_ s: String) -> String {
        let letters = s.filter(\.isLetter)
        guard !letters.isEmpty, letters == letters.uppercased() else { return s }
        return s.lowercased().split(separator: " ").enumerated().map { i, w in
            let word = String(w)
            return i > 0 && smallTitleWords.contains(word) ? word : word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    // MARK: Classify

    /// Auto-tags each line. This is what the parser uses, and what the
    /// "Tag Lines" view starts from.
    public static func classify(_ text: String) -> [PhotoTaggedLine] {
        let raw = text.components(separatedBy: .newlines).map(clean).filter { !$0.isEmpty }
        var out: [PhotoTaggedLine] = []
        var mode: PhotoLineRole? = nil
        var stepsStarted = false, notesAfterSteps = false
        var titleOpen = true // still at the top, where a title can be
        var hasTitle = false
        var lastContent: PhotoLineRole? = nil
        var previousText = ""
        var numbered = false
        let anyIngredientAhead: (Int) -> Bool = { i in raw[(i + 1)...].contains { hasQuantity($0) } }
        for (i, line) in raw.enumerated() {
            var role: PhotoLineRole
            if isDivider(line) {
                role = .ignore
                if stepsStarted { notesAfterSteps = true; lastContent = nil }
            } else if isNoise(line) {
                role = .ignore
            } else if let h = header(line) {
                role = .ignore
                mode = h
                if h == .step { stepsStarted = true }
                if h == .note { notesAfterSteps = stepsStarted }
                lastContent = nil; titleOpen = false
            } else if meta(line) != nil, line.count < 70 {
                role = .meta; titleOpen = false
            } else if notesAfterSteps || (mode == .note) {
                role = .note
            } else if isNumberedStep(line) {
                role = .step; stepsStarted = true; mode = .step; numbered = true; titleOpen = false
            } else if stepsStarted {
                if numbered, line.range(of: #"^(tip|note|cook's note)s?\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
                    role = .note; notesAfterSteps = true
                } else if lastContent == .step || lastContent == .continuation {
                    let newSentence = !numbered && previousText.range(of: #"[.!?]$"#, options: .regularExpression) != nil
                    role = newSentence ? .step : .continuation
                } else {
                    role = .step
                }
            } else if titleOpen, isCapsTitleLine(line), !hasQuantity(line) {
                role = hasTitle ? .continuation : .title
                hasTitle = true
                if role == .continuation { out.append(PhotoTaggedLine(id: i, text: line, role: .continuation)); previousText = line; continue }
            } else if titleOpen, !hasTitle, !hasQuantity(line), !looksLikeStep(line), words(line).count <= 8 {
                role = .title; hasTitle = true; titleOpen = false
            } else if lastContent == .ingredient || (lastContent == .continuation && out.last(where: { ![.continuation, .ignore].contains($0.role) })?.role == .ingredient),
                      isIngredientContinuation(line, after: previousText) {
                role = .continuation
            } else if hasQuantity(line) {
                role = .ingredient; titleOpen = false
            } else if mode == .ingredient {
                role = looksLikeStep(line) && line.hasSuffix(".") ? .step : .ingredient
                if role == .step { stepsStarted = true }
            } else if lastContent == .note || (lastContent != .ingredient && mode == nil && anyIngredientAhead(i) && !out.contains { $0.role == .ingredient }) {
                // Prose before the ingredients: the headnote.
                role = lastContent == .note ? .continuation : .note
                titleOpen = false
                if role == .continuation, hasQuantity(line) { role = .ingredient }
            } else if looksLikeStep(line) {
                role = .step; stepsStarted = true
            } else if looksLikeBareIngredient(line) {
                role = .ingredient
            } else {
                role = .step; stepsStarted = true
            }
            if role == .title { titleOpen = !isCapsTitleLine(line) ? false : true }
            if role != .ignore && role != .title && role != .meta {
                if role == .continuation, lastContent == .note { /* stays note */ } else { lastContent = role }
                if role != .continuation { titleOpen = false }
            }
            if role == .note { lastContent = .note }
            if role != .ignore { previousText = line }
            out.append(PhotoTaggedLine(id: i, text: line, role: role))
        }
        return out
    }

    // MARK: Build

    /// Builds the recipe from tagged lines (auto or user-corrected).
    public static func draft(from tagged: [PhotoTaggedLine]) -> RecipeDraft {
        let parser = IngredientParser()
        let timers = TimerExtractor()
        var title = ""
        var ingredientLines: [String] = []
        var stepLines: [String] = []
        var notes: [String] = [] // paragraphs
        var headnote: String?
        var m = Meta()
        var last: PhotoLineRole?
        var noteBreak = true
        for line in tagged {
            switch line.role {
            case .ignore:
                noteBreak = true
                continue
            case .meta:
                if let x = meta(line.text) {
                    m.servings = x.servings ?? m.servings; m.prep = x.prep ?? m.prep
                    m.cook = x.cook ?? m.cook; m.total = x.total ?? m.total
                }
                noteBreak = true
                continue
            case .title: title = title.isEmpty ? line.text : title + " " + line.text; last = .title
            case .ingredient: ingredientLines.append(line.text); last = .ingredient
            case .step: stepLines.append(strippingStepNumber(line.text)); last = .step
            case .note:
                if noteBreak || notes.isEmpty || last != .note { notes.append(line.text) } else { notes[notes.count - 1] += " " + line.text }
                if headnote == nil, ingredientLines.isEmpty, stepLines.isEmpty { headnote = "" }
                last = .note
            case .continuation:
                switch last {
                case .title: title += " " + line.text
                case .ingredient where !ingredientLines.isEmpty: ingredientLines[ingredientLines.count - 1] += " " + line.text
                case .step where !stepLines.isEmpty: stepLines[stepLines.count - 1] += " " + line.text
                case .note where !notes.isEmpty: notes[notes.count - 1] += " " + line.text
                default: stepLines.append(line.text); last = .step
                }
            }
            noteBreak = false
        }
        let joinFix = { (s: String) in s.replacingOccurrences(of: #"(\w)- (\w)"#, with: "$1$2", options: .regularExpression) }
        ingredientLines = ingredientLines.map(joinFix); stepLines = stepLines.map(joinFix); notes = notes.map(joinFix)
        let ingredients = ingredientLines.enumerated().map { parser.parse($1, order: $0) }
        let steps = stepLines.enumerated().map { StepDraft(order: $0, text: $1, timers: timers.extractTimers(from: $1)) }
        var draft = RecipeDraft(title: titleCased(title), ingredients: ingredients, steps: steps)
        // The headnote becomes the description; tips and notes stay in notes.
        if headnote != nil, !notes.isEmpty { draft.summary = notes.removeFirst() }
        draft.notes = notes.isEmpty ? nil : notes.joined(separator: "\n\n")
        draft.servings = m.servings
        draft.prepMinutes = m.prep; draft.cookMinutes = m.cook; draft.totalMinutes = m.total
        return draft
    }

    public static func draft(fromText text: String) -> RecipeDraft { draft(from: classify(text)) }
    public static func draft(fromLines lines: [OCRLine]) -> RecipeDraft { draft(fromText: OCRLayout.orderedLines(lines).joined(separator: "\n")) }
}
