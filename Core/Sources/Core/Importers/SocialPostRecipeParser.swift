import Foundation

/// The result of reading a social-media post (an X post, a thread, pasted
/// post text) as a recipe: which lines are ingredients, which are steps, and
/// everything else. Pure data, so it can be unit-tested without a UI.
public struct SocialPostParse: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var text: String
        public var section: String?
        public init(text: String, section: String? = nil) {
            self.text = text
            self.section = section
        }
    }

    public enum Reliability: String, Sendable {
        /// An ingredient list *and* steps were found.
        case structured
        /// Something recipe-shaped was found, but it's missing a half (no steps,
        /// or no ingredient list) or the steps were inferred without a heading
        /// or numbering. The Review screen shows `warnings`.
        case partial
        /// Not enough structure to build a recipe without guessing.
        case unusable
    }

    public var title: String?
    public var ingredients: [Item]
    public var steps: [Item]
    /// Lines that were neither ingredients nor steps (intro, tips, credits…).
    public var notes: [String]
    public var servings: Int?
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    public var warnings: [String]
    public var reliability: Reliability
    /// Every line that survived clean-up, in order (links, hashtags, "follow
    /// me" and similar already removed) — used for the notes-only fallback.
    public var cleanedLines: [String]
}

/// Turns the raw text of an X post / thread (or text pasted from one) into a
/// recipe *conservatively*.
///
/// The old path ran the whole post through a "first line is the title,
/// anything starting with a digit is an ingredient, **everything else is a
/// step**" heuristic, so intros, hashtags, replies, "follow me" lines and
/// outros all ended up as steps. This parser instead:
///
/// 1. strips post furniture (links, `@mentions`, `#hashtags`, `RT @x:`,
///    thread markers like `1/5`, engagement and promo lines, emoji-only lines);
/// 2. recognises section headers (`Ingredients`, `Method`, `Directions`,
///    `Steps`, `What you'll need`, emoji-decorated variants, `Tip:`…);
/// 3. classifies each remaining line as an ingredient (quantity/unit pattern,
///    bullets, or an unquantified item inside an Ingredients section), a step
///    (numbered, bulleted, or starting with a cooking verb), or a note;
/// 4. when unsure, puts the line in **notes**, never in steps;
/// 5. reports `unusable` when there isn't an ingredient list or real steps,
///    so the app can say so instead of importing a mess.
public enum SocialPostRecipeParser {

    public static func parse(_ raw: String, fallbackTitle: String? = nil) -> SocialPostParse {
        var engine = Engine(fallbackTitle: fallbackTitle)
        return engine.run(raw)
    }

    /// Builds the draft shown on the Review Import screen.
    public static func draft(from parse: SocialPostParse, sourceURL: URL? = nil, sourceName: String? = nil) -> RecipeDraft {
        let ingredientParser = IngredientParser()
        let timerExtractor = TimerExtractor()
        let ingredients = parse.ingredients.enumerated().map { index, item -> IngredientDraft in
            var draft = ingredientParser.parse(item.text, order: index)
            draft.section = item.section
            return draft
        }
        let steps = parse.steps.enumerated().map { index, item in
            StepDraft(order: index, text: item.text, section: item.section, timers: timerExtractor.extractTimers(from: item.text))
        }
        let notes = parse.notes.isEmpty ? nil : parse.notes.joined(separator: "\n")
        return RecipeDraft(
            title: parse.title ?? "Recipe",
            sourceURL: sourceURL,
            sourceName: sourceName,
            servings: parse.servings,
            prepMinutes: parse.prepMinutes,
            cookMinutes: parse.cookMinutes,
            ingredients: ingredients,
            steps: steps,
            notes: notes,
            reviewNotices: parse.warnings.isEmpty ? nil : parse.warnings
        )
    }

    /// The "safe fallback" for a post that can't be structured reliably: the
    /// cleaned text goes into the recipe's notes, with no ingredients or steps
    /// invented, for the user to fill in by hand.
    public static func notesOnlyDraft(from parse: SocialPostParse, sourceURL: URL? = nil, sourceName: String? = nil) -> RecipeDraft {
        let body = parse.cleanedLines.dropFirst(parse.title != nil && parse.cleanedLines.first != nil ? 1 : 0)
        let notes = body.joined(separator: "\n")
        return RecipeDraft(
            title: parse.title ?? "Recipe",
            sourceURL: sourceURL,
            sourceName: sourceName,
            notes: notes.isEmpty ? nil : notes,
            reviewNotices: ["Nothing was sorted into ingredients or steps. The post text is in Notes — add the ingredients and steps yourself."]
        )
    }
}

// MARK: - Regex helpers

private enum Rx {
    static func test(_ s: String, _ pattern: String, ci: Bool = true) -> Bool {
        s.range(of: pattern, options: ci ? [.regularExpression, .caseInsensitive] : [.regularExpression]) != nil
    }

    static func replace(_ s: String, _ pattern: String, _ template: String = "", ci: Bool = true) -> String {
        s.replacingOccurrences(of: pattern, with: template, options: ci ? [.regularExpression, .caseInsensitive] : [.regularExpression])
    }

    /// Capture groups 1…n of the first match (`""` for groups that didn't take part).
    static func groups(_ s: String, _ pattern: String, ci: Bool = true) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: ci ? [.caseInsensitive] : []) else { return nil }
        let full = NSRange(s.startIndex..., in: s)
        guard let match = regex.firstMatch(in: s, range: full) else { return nil }
        var out: [String] = []
        for i in 1..<max(match.numberOfRanges, 1) {
            if let r = Range(match.range(at: i), in: s) { out.append(String(s[r])) } else { out.append("") }
        }
        return out
    }
}

// MARK: - Vocabulary

private enum Vocab {
    /// Imperative cooking verbs that are unambiguous at the start of a line.
    static let verbs: Set<String> = [
        "add", "stir", "mix", "whisk", "combine", "fold", "blend", "pour", "heat", "preheat", "bake", "roast",
        "broil", "grill", "fry", "saute", "sauté", "sear", "simmer", "boil", "steam", "poach", "cook", "brown",
        "toast", "chop", "dice", "slice", "mince", "grate", "shred", "peel", "cut", "trim", "crush", "mash",
        "knead", "roll", "shape", "spread", "layer", "sprinkle", "drizzle", "marinate", "chill", "cool",
        "refrigerate", "freeze", "drain", "rinse", "wash", "pat", "squeeze", "strain", "sift", "beat",
        "melt", "dissolve", "reduce", "thicken", "serve", "transfer", "remove", "place", "arrange", "cover",
        "uncover", "flip", "toss", "coat", "dip", "dredge", "bring", "lower", "increase", "let", "allow",
        "leave", "keep", "wait", "stuff", "fill", "wrap", "tie", "skewer", "score", "deglaze", "whip", "scoop",
        "spoon", "ladle", "pulse", "puree", "purée", "crack", "separate", "soak", "grease", "cube", "halve",
        "quarter", "core", "seed", "pit", "taste", "adjust", "check", "test", "start", "begin", "continue",
        "repeat", "finish", "take", "grab", "get", "use", "make", "put", "turn", "stand", "divide", "portion",
        "microwave", "air-fry", "airfry", "caramelize", "caramelise", "blanch", "cream", "shake", "swirl",
        "smash", "prick", "brush", "rub", "dust", "pop", "slide", "gather", "gently", "carefully", "slowly",
        "meanwhile", "reserve", "set", "line", "top", "season", "garnish", "form", "press", "rest", "dry",
        "oil", "butter", "salt", "pepper", "flour", "process", "enjoy", "follow", "parboil", "par-boil", "bloom",
        "proof", "ferment", "stretch", "weigh", "measure", "preheat", "dollop", "skim", "reheat", "warm", "defrost", "thaw",
        "sweat", "reserve", "squish", "assemble", "build", "load", "sandwich", "double", "triple", "cut", "mist", "spritz",
    ]

    /// Verbs that are also common food words ("Top sirloin", "Salt", "Oil"):
    /// only read as an instruction when followed by a function word.
    static let softVerbs: Set<String> = [
        "set", "line", "top", "season", "garnish", "form", "press", "rest", "dry", "oil", "butter", "salt",
        "pepper", "flour", "process", "cream", "gently", "carefully", "slowly", "meanwhile", "enjoy",
    ]

    /// Soft verbs that are mostly ingredient names ("Salt to taste").
    static let foodSoft: Set<String> = ["salt", "pepper", "oil", "butter", "flour", "cream", "dry"]
    static let foodSoftNext: Set<String> = ["the", "a", "your", "each", "both", "all", "generously", "lightly", "well", "it"]

    static let softNext: Set<String> = [
        "with", "the", "a", "an", "it", "each", "to", "into", "aside", "until", "for", "in", "on", "down",
        "everything", "your", "some", "gently", "well", "together", "over", "off", "out", "up", "overnight",
        "generously", "lightly", "both", "all", "them", "these", "those", "add", "stir", "mix", "cook", "bake",
        "fold", "pour", "remove", "transfer", "and",
    ]

    static let strictVerbs: Set<String> = verbs.subtracting(softVerbs)

    static let unitWords: Set<String> = Set(UnitDictionary.aliasToCanonical.keys.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }).union([
        "cl", "dl", "mg", "tin", "tins", "packet", "packets", "handful", "handfuls", "knob", "splash", "drizzle",
        "glug", "squeeze", "sprinkle", "bulb", "bulbs", "fillet", "fillets", "rasher", "rashers", "strip", "strips",
        "wedge", "wedges", "leaf", "leaves", "cube", "cubes", "tub", "bottle", "bottles", "bag", "bags", "box",
        "boxes", "block", "ear", "ears", "rib", "ribs", "dollop", "scoop", "scoops", "cm", "inch", "inches",
        "tablespoonful", "teaspoonful", "ball", "balls",
    ])

    /// After a number these mean "not an ingredient".
    static let nonIngredientAfterNumber: Set<String> = [
        "minutes", "minute", "min", "mins", "hours", "hour", "hrs", "hr", "seconds", "second", "secs", "sec",
        "days", "day", "weeks", "week", "degrees", "degree", "deg", "x", "times", "steps", "step", "ways", "way",
        "reasons", "tips", "people", "servings", "serving", "ingredients", "ingredient", "things", "pm", "am",
        "percent", "calories", "cal", "kcal", "star", "stars", "minutes.", "pan", "pot", "step-by-step",
    ]

    /// Words that don't appear in an ingredient name but do in chatter.
    static let chatterWords: Set<String> = [
        "i", "you", "we", "it", "this", "that", "they", "my", "your", "is", "are", "was", "will", "so", "very",
        "super", "just", "best", "ever", "love", "enjoy", "easy", "delicious", "tasty", "great", "amazing",
        "perfect", "good", "yummy", "healthy", "thanks", "thank", "hope", "here", "there", "now", "then", "if",
        "when", "enjoy", "recipe", "dinner", "lunch", "tonight", "today", "follow", "share", "like",
    ]

    static let numberWords: [String: String] = [
        "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8",
        "nine": "9", "ten": "10", "twelve": "12", "half": "1/2",
    ]

    static let commonFractions: Set<String> = ["1/2", "1/3", "1/4", "2/3", "3/4", "1/8", "3/8", "5/8", "7/8", "1/6", "5/6"]

    /// Lines dropped outright: engagement bait, promo, X's UI chrome.
    static let fluffPatterns: [String] = [
        #"\bfollow\s+(?:me|us|my|our|for|along|back)\b"#,
        #"\bfollow\s*@"#,
        #"\b(?:re-?tweet|re-?post)\b"#,
        #"(?:^|[^\p{L}\p{N}])rts?(?:[^\p{L}\p{N}]|$)"#,
        #"\b(?:like|share|save|bookmark|subscribe)\s*(?:\+|&|/|,)\s*(?:rt|retweet|share|follow|comment|save|bookmark|repost|like)"#,
        #"\b(?:like|share|save|subscribe)\s+(?:this|these|for\s+later|if\s+you|and\s+(?:share|follow|save|subscribe)|the\s+(?:post|thread|video))\b"#,
        #"\bbookmark"#,
        #"\bsubscribe\b"#,
        #"\b(?:tag|dm|message)\s+(?:me|us|a\s+friend|someone|your|@)"#,
        #"\bdm\s+(?:me|for)\b"#,
        #"\b(?:full\s+recipe|recipe\s+(?:link|below|here)|link)\s+(?:is\s+)?(?:in|below|on|at)\b"#,
        #"\bfull\s+recipe\b"#,
        #"\bin\s+(?:the\s+|my\s+)?(?:replies|comments|bio|first\s+comment|thread\s+below)\b"#,
        #"\blink\s+in\s+(?:my\s+)?bio\b"#,
        #"\b(?:use\s+code|promo\s+code|discount|coupon|sponsored|paid\s+partnership|affiliate|giveaway|newsletter)\b"#,
        #"\b(?:sign\s+up|join\s+(?:my|our|the)|pre-?order|order\s+(?:now|my)|visit\s+(?:my|our)|check\s+out|business\s+inquiries|collab(?:oration)?s?)\b"#,
        #"\bmy\s+(?:cookbook|book|course|ebook|e-book|app|store|shop|website|channel|youtube|substack|newsletter)\b"#,
        #"\b(?:click|swipe)\b"#,
        #"\bthank(?:s| you)\s+(?:for\s+(?:reading|watching|the\s+\w+|all|your|following|stopping)|everyone|all\b|so\s+much)"#,
        #"\blet\s+me\s+know\b"#,
        #"\b(?:comment\s+(?:below|your|[\"'“‘])|drop\s+a\b|reply\s+(?:with|below)|what\s+do\s+you\s+think|who(?:'|’)?s\s+(?:making|trying)|would\s+you\s+(?:try|make|eat)|have\s+you\s+tried)"#,
        #"\bturn\s+on\s+(?:post\s+)?notifications\b"#,
        #"\bmore\s+(?:recipes?|content|like\s+this)\b"#,
        #"\b(?:in\s+this|a|the\s+following|short|quick)\s+thread\b"#,
        #"^thread\b"#,
        #"\bshow\s+(?:more|this\s+thread)\b"#,
        #"\bread\s+\d+\s+repl"#,
        #"\btranslate\s+post\b"#,
        #"^replying\s+to\b"#,
        #"^\d[\d.,]*\s?[kKmM]?\s+(?:views?|likes?|reposts?|retweets?|replies|bookmarks?|quotes?)\b"#,
        #"^\d{1,2}:\d{2}\s*[ap]\.?m\.?\s*[·•\-–]"#,
        #"^(?:quote|relevant people|what(?:'|’)?s happening|show probable spam)$"#,
        #"^(?:enjoy\b|hope\s+you|happy\s+cooking|bon\s+app|buon\s+app|yum+\b|so\s+good\b|trust\s+me|you(?:'|’)?ll\s+love|dig\s+in|that(?:'|’)?s\s+it\b|voil|delicious\b|nailed\s+it|you(?:'|’)?re\s+welcome|cheers\b|xoxo|ps\b|p\.s)"#,
        #"^here(?:'|’)?s\s+(?:how\b|(?:the|my)\s+(?:recipe|step|breakdown|thread)|a\s+(?:quick|simple|easy|thread))"#,
        #"\brecipe\s+(?:below|👇)"#,
        #"^(?:👇|⬇️|⬇)+$"#,
    ]

    /// Hype that's only dropped once a title has been taken from an earlier line.
    static let hypePatterns: [String] = [
        #"\b(?:game[\s-]?changer|must[\s-]try|life[\s-]?changing|obsessed|go(?:es|ing)\s+viral|viral)\b"#,
        #"\byou\s+(?:need|have)\s+to\s+(?:try|make|see)\b"#,
        #"\bwill\s+(?:change\s+your|blow\s+your)\b"#,
        #"\b(?:your\s+)?(?:family|kids|everyone|friends)\s+(?:will\s+)?(?:love|devour)\b"#,
        #"\bbest\s+(?:[\p{L}\-]+\s+){0,3}(?:ever|you(?:'|’)?ll)\b"#,
    ]
}

// MARK: - Engine

private struct Engine {
    enum Mode { case preamble, ingredients, method, notes }
    enum HeaderKind { case ingredients, method, notes }

    struct PLine {
        var text: String
        var number: Int?
        var bulleted: Bool
        var colon: Bool
        var blankBefore: Bool
        var hasMention: Bool
    }

    var fallbackTitle: String?
    var title: String?
    var ingredients: [SocialPostParse.Item] = []
    var steps: [SocialPostParse.Item] = []
    var notes: [(text: String, deferred: Bool)] = []
    var unsureNotes = 0
    var servings: Int?
    var prep: Int?
    var cook: Int?
    var section: String?
    var mode: Mode = .preamble
    var explicitIngredients = false
    var explicitMethod = false
    var numberedSteps = 0
    var stepLabels = 0
    var stepsFromMethodSection = 0

    init(fallbackTitle: String?) { self.fallbackTitle = fallbackTitle }

    // MARK: Run

    mutating func run(_ raw: String) -> SocialPostParse {
        let prepared = Self.prepare(raw)
        let lines = prepared.filter { !$0.text.isEmpty }
        stepLabels = prepared.count - lines.count // lone "Step 2" lines
        let n = lines.count

        // Ingredient candidates (needs neighbours, so computed up front).
        var lead = [Form?](repeating: nil, count: n)
        var trailing = [String?](repeating: nil, count: n)
        for i in 0..<n {
            lead[i] = Self.leadForm(lines[i].text)
            trailing[i] = Self.trailingForm(lines[i].text)
        }
        var ingText = [String?](repeating: nil, count: n)
        for i in 0..<n {
            let prev = i > 0, next = i + 1 < n
            if let f = lead[i] {
                if f.unitLed {
                    let isolated = !(prev && Self.isCand(lead[i - 1], trailing[i - 1])) && !(next && Self.isCand(lead[i + 1], trailing[i + 1]))
                    if !isolated || Self.wordCount(lines[i].text) <= 6 || lines[i].bulleted { ingText[i] = Self.normalizeIngredient(lines[i].text) }
                } else {
                    let supported = (prev && Self.isCand(lead[i - 1], trailing[i - 1])) || (next && Self.isCand(lead[i + 1], trailing[i + 1]))
                    if supported || lines[i].bulleted { ingText[i] = Self.normalizeIngredient(lines[i].text) }
                }
            } else if let t = trailing[i] {
                let supported = (prev && trailing[i - 1] != nil) || (next && trailing[i + 1] != nil)
                if supported || lines[i].bulleted { ingText[i] = Self.normalizeIngredient(t) }
            }
        }

        let hasHeaders = lines.contains { Self.headerKind($0.text) != nil && Self.headerKind($0.text)?.kind != .notes }
        let candidateCount = ingText.compactMap { $0 }.count

        var previousWasStep = false
        var previousWasIngredient = false
        var cleaned: [String] = []

        for i in 0..<n {
            let line = lines[i]
            let text = line.text
            cleaned.append(text)
            let wasStep = previousWasStep
            let wasIngredient = previousWasIngredient
            previousWasStep = false
            previousWasIngredient = false

            if consumeMeta(text) { continue }

            if let header = Self.headerKind(text) {
                apply(header: header)
                continue
            }

            if line.hasMention {
                addNote(text, unsure: true)
                continue
            }

            let instr = Self.isInstructional(text)
            let colonLabel = line.colon && Self.wordCount(text) <= 4 && ingText[i] == nil && !instr && line.number == nil

            if colonLabel {
                if title == nil && mode == .preamble && Self.isTitleCandidate(text) {
                    title = Self.cleanTitle(text)
                } else if mode == .ingredients || mode == .method {
                    section = Self.cleanSectionLabel(text)
                }
                continue
            }

            if Self.matchesAny(text, Vocab.hypePatterns), ingText[i] == nil, line.number == nil,
               !(i == 0 && title == nil && mode == .preamble && Self.isTitleCandidate(text)) {
                continue
            }

            if mode == .preamble, title == nil {
                let nextIsStep = i + 1 < n && (lines[i + 1].number != nil || Self.isInstructional(lines[i + 1].text))
                let stepLike = instr && nextIsStep && !Self.isTitleCase(text)
                if ingText[i] == nil, line.number == nil, Self.isTitleCandidate(text), !(line.bulleted && instr), !stepLike {
                    title = Self.cleanTitle(text)
                    continue
                }
                // The first meaningful line can't be a title: leave `title` nil
                // (fallback is applied at the end) and classify it below.
            }

            if mode == .notes {
                addNote(text)
                continue
            }

            let candidate = ingText[i]

            switch mode {
            case .preamble:
                if let c = candidate {
                    mode = .ingredients
                    ingredients.append(.init(text: c, section: section))
                    previousWasIngredient = true
                } else if line.number != nil, instr || Self.wordCount(text) >= 4 {
                    mode = .method
                    addStep(text, numbered: true)
                    previousWasStep = true
                } else if instr, line.bulleted {
                    mode = .method
                    addStep(text)
                    previousWasStep = true
                } else if instr, !hasHeaders, candidateCount < 2 {
                    // No headers and no ingredient list anywhere: a run of
                    // imperative lines is the best signal there is.
                    mode = .method
                    addStep(text)
                    previousWasStep = true
                } else {
                    addNote(text, unsure: true)
                }

            case .ingredients:
                if let c = candidate ?? (lead[i] != nil ? Self.normalizeIngredient(text) : nil) {
                    ingredients.append(.init(text: c, section: section))
                    previousWasIngredient = true
                } else if line.number != nil, instr || Self.wordCount(text) >= 4 {
                    mode = .method
                    section = nil
                    addStep(text, numbered: true)
                    previousWasStep = true
                } else if instr, Self.wordCount(text) >= 3 {
                    mode = .method
                    section = nil
                    addStep(text)
                    previousWasStep = true
                } else if line.number == nil, Self.looksLikeBareIngredient(text, explicit: explicitIngredients || wasIngredient, bulleted: line.bulleted) {
                    ingredients.append(.init(text: Self.normalizeIngredient(text), section: section))
                    previousWasIngredient = true
                } else {
                    addNote(text, unsure: true)
                }

            case .method:
                if line.number != nil || (line.bulleted && (instr || Self.wordCount(text) >= 3) && candidate == nil) {
                    addStep(text, numbered: line.number != nil)
                    previousWasStep = true
                } else if let c = candidate, !instr, Self.isCand(lead[i], trailing[i]), hasAdjacentCandidate(ingText, i) {
                    // A quantity list after the steps: more ingredients.
                    mode = .ingredients
                    section = nil
                    ingredients.append(.init(text: c, section: section))
                    previousWasIngredient = true
                } else if instr {
                    addStep(text)
                    previousWasStep = true
                } else if wasStep, !steps.isEmpty, let first = text.unicodeScalars.first, CharacterSet.lowercaseLetters.contains(first), !line.blankBefore {
                    // A wrapped line of the previous step.
                    steps[steps.count - 1].text += " " + text
                    previousWasStep = true
                } else if explicitMethod {
                    notes.append((text, true)); unsureNotes += 1
                } else {
                    addNote(text, unsure: true)
                }

            case .notes:
                addNote(text)
            }
        }

        return finish(cleaned: cleaned)
    }

    // MARK: Pieces

    private func hasAdjacentCandidate(_ ing: [String?], _ i: Int) -> Bool {
        (i > 0 && ing[i - 1] != nil) || (i + 1 < ing.count && ing[i + 1] != nil)
    }

    private mutating func addNote(_ text: String, unsure: Bool = false) {
        notes.append((text, false))
        if unsure { unsureNotes += 1 }
    }

    private mutating func addStep(_ text: String, numbered: Bool = false) {
        if mode == .method, explicitMethod { stepsFromMethodSection += 1 }
        if numbered { numberedSteps += 1 }
        steps.append(.init(text: Self.stepText(text), section: section))
    }

    private mutating func apply(header: (kind: HeaderKind, inline: String?, servings: Int?)) {
        section = nil
        if let s = header.servings { servings = s }
        switch header.kind {
        case .ingredients:
            mode = .ingredients
            explicitIngredients = true
            if let inline = header.inline {
                let pieces = Self.splitInlineList(inline)
                for piece in pieces where Rx.test(piece, #"\p{L}"#) {
                    ingredients.append(.init(text: Self.normalizeIngredient(piece), section: nil))
                }
            }
        case .method:
            mode = .method
            explicitMethod = true
            if let inline = header.inline, Rx.test(inline, #"\p{L}"#) {
                addStep(inline)
            }
        case .notes:
            mode = .notes
            if let inline = header.inline, Rx.test(inline, #"\p{L}"#) { addNote(inline) }
        }
    }

    /// "Serves 4", "Makes 12", "Prep: 10 min | Cook: 20 min" — consumed so they
    /// don't land in notes or steps.
    private mutating func consumeMeta(_ text: String) -> Bool {
        guard text.count <= 80 else { return false }
        var consumed = false
        if let g = Rx.groups(text, #"^(?:serves?|servings?|makes|yields?|feeds)\s*:?\s*(\d{1,3})\b"#) {
            servings = Int(g[0])
            consumed = true
        } else if Rx.test(text, #"^(?:prep|cook|total)(?:\s+time)?\s*:\s*\d"#)
                    || Rx.test(text, #"^(?:prep|cook|total)(?:\s+time)?\s*:?\s*\d+\s*(?:hours?|hrs?|hr|h|minutes?|mins?|min|m)\b(?:\s*[|·•,&]|\s*$)"#) {
            consumed = true
        }
        if consumed {
            for (key, value) in Self.timeMatches(text) {
                if key == "prep" { prep = value } else if key == "cook" { cook = value }
            }
        }
        return consumed
    }

    private static func timeMatches(_ text: String) -> [(String, Int)] {
        guard let regex = try? NSRegularExpression(pattern: #"(prep|cook|total)(?:\s+time)?\s*:?\s*(\d+)\s*(hours?|hrs?|hr|h|minutes?|mins?|min|m)\b"#, options: [.caseInsensitive]) else { return [] }
        let full = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: full).compactMap { m in
            guard let k = Range(m.range(at: 1), in: text), let v = Range(m.range(at: 2), in: text), let u = Range(m.range(at: 3), in: text),
                  let value = Int(text[v]) else { return nil }
            let minutes = text[u].lowercased().hasPrefix("h") ? value * 60 : value
            return (text[k].lowercased(), minutes)
        }
    }

    // MARK: Finish

    private mutating func finish(cleaned: [String]) -> SocialPostParse {
        // An explicit Method header with no numbered/bulleted/imperative line
        // under it: trust the header and take its sentences as the steps.
        if explicitMethod, stepsFromMethodSection == 0, steps.isEmpty {
            let sentences = notes.filter { $0.deferred && Self.wordCount($0.text) >= 4 }.map(\.text)
            if !sentences.isEmpty {
                steps = sentences.map { .init(text: Self.stepText($0), section: nil) }
                notes.removeAll { $0.deferred && sentences.contains($0.text) }
            }
        }

        var seen = Set<String>()
        let noteLines = notes.map(\.text).filter { seen.insert($0.lowercased()).inserted }

        var warnings: [String] = []
        let ingCount = ingredients.count
        let stepCount = steps.count
        let stepsStrong = explicitMethod || numberedSteps >= 2 || stepLabels >= 2
        let reliability: SocialPostParse.Reliability

        if ingCount >= 2 && stepCount >= 1 {
            reliability = .structured
        } else if ingCount >= 2 {
            reliability = .partial
            warnings.append("Found the ingredients but no steps. Add the steps below, or paste the full text with a “Steps” heading.")
        } else if stepCount >= 2 && stepsStrong {
            reliability = .partial
            warnings.append("Found steps but no ingredient list. Add the ingredients below if you need them.")
        } else if stepCount >= 3 {
            reliability = .partial
            warnings.append("No ingredient list or “Steps” heading was found, so these steps were picked out by their cooking verbs. Check them carefully.")
        } else {
            reliability = .unusable
        }

        if reliability != .unusable, unsureNotes > 0 {
            warnings.append("Text that wasn’t clearly an ingredient or a step was put in Notes instead of the steps.")
        }

        let resolvedTitle: String? = title ?? fallbackTitle
        return SocialPostParse(
            title: resolvedTitle,
            ingredients: ingredients,
            steps: steps,
            notes: noteLines,
            servings: servings,
            prepMinutes: prep,
            cookMinutes: cook,
            warnings: warnings,
            reliability: reliability,
            cleanedLines: cleaned
        )
    }

    // MARK: - Line preparation

    static func prepare(_ raw: String) -> [PLine] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "[\u{00A0}\u{2002}-\u{200A}\u{202F}\u{205F}\u{3000}]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[\u{200B}\u{2060}\u{FEFF}\u{200D}\u{200E}\u{200F}]", with: "", options: .regularExpression)
        var out: [PLine] = []
        var blank = true
        for rawLine in normalized.components(separatedBy: "\n") {
            guard var parsed = prepareLine(rawLine) else {
                blank = true
                continue
            }
            parsed.blankBefore = blank
            blank = false
            out.append(parsed)
        }
        return mergingSplitTimeLines(out)
    }

    /// Recipe cards copied from websites put the label and the value on
    /// separate lines ("Prep Time" / "15 minutes"). Rejoin them as
    /// "Prep Time: 15 minutes" so they're read as the recipe's times instead
    /// of landing in notes.
    private static func mergingSplitTimeLines(_ lines: [PLine]) -> [PLine] {
        var out: [PLine] = []
        var i = 0
        while i < lines.count {
            var line = lines[i]
            if i + 1 < lines.count,
               Rx.test(line.text, #"^(?:prep|cook|total)(?:\s+time)?$"#),
               Rx.test(lines[i + 1].text, #"^\d+\s*(?:hours?|hrs?|hr|minutes?|mins?|min)\b[\p{L}\d\s]*$"#) {
                line.text = "\(line.text): \(lines[i + 1].text)"
                out.append(line)
                i += 2
                continue
            }
            out.append(line)
            i += 1
        }
        return out
    }

    private static func prepareLine(_ rawLine: String) -> PLine? {
        var line = rawLine.trimmingCharacters(in: .whitespaces)
        if line.isEmpty { return nil }

        // Links and X furniture.
        line = Rx.replace(line, #"\b(?:https?://|www\.)\S+"#)
        line = Rx.replace(line, #"\bpic\.(?:twitter|x)\.com/\S+"#)
        line = Rx.replace(line, #"\b(?:t\.co|bit\.ly|youtu\.be|tinyurl\.com|ow\.ly|buff\.ly|linktr\.ee|lnkd\.in|amzn\.to)/\S*"#)
        line = line.replacingOccurrences(of: "🧵", with: "")
        line = line.trimmingCharacters(in: .whitespaces)
        line = Rx.replace(line, #"^RT\s+@\w+:?\s*"#, "", ci: false)
        // A line that opens with @mentions is a reply to someone, not recipe text.
        if Rx.test(line, #"^@[A-Za-z0-9_]{1,15}\b"#) { return nil }
        if line.isEmpty { return nil }

        // Hashtag / mention-only lines.
        if Rx.test(line, #"^(?:[#@][\p{L}\p{N}_]+[\s,]*)+$"#) { return nil }
        line = Rx.replace(line, #"(?:\s+#[\p{L}_][\p{L}\p{N}_]*)+\s*$"#)
        line = Rx.replace(line, #"(?<![\p{L}\p{N}&/])#([\p{L}_][\p{L}\p{N}_]*)"#, "$1")
        line = line.trimmingCharacters(in: .whitespaces)
        let hasMention = Rx.test(line, #"(?<![\p{L}\p{N}_.])@[A-Za-z0-9_]{1,15}"#)

        // Thread markers: "1/5 …", "(2/7) …", "3/ …", "… (4/7)".
        line = stripThreadMarker(line)
        line = Rx.replace(line, #"\s*\(\s*\d{1,2}\s*/\s*\d{1,2}\s*\)\s*$"#)
        if let g = Rx.groups(line, #"^(.{8,}?)\s+(\d{1,2})/(\d{1,2})$"#), let a = Int(g[1]), let b = Int(g[2]), b >= 3, a <= b, !Vocab.commonFractions.contains("\(a)/\(b)") {
            line = g[0]
        }

        // Leading bullets / emoji.
        let beforeSymbols = line
        line = strippingLeadingSymbols(line)
        var bulleted = line != beforeSymbols && !beforeSymbols.hasPrefix("(")

        var number: Int?
        if let g = Rx.groups(line, #"^([0-9])\x{FE0F}?\x{20E3}\s*(.*)$"#) {
            number = Int(g[0]); line = g[1]; bulleted = false
        } else if let first = line.unicodeScalars.first, (0x2460...0x2473).contains(first.value) {
            number = Int(first.value - 0x2460 + 1); line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces); bulleted = false
        } else if Rx.test(line, #"^step\s*#?\s*\d{1,2}\s*$"#) {
            return PLine(text: "", number: nil, bulleted: false, colon: false, blankBefore: false, hasMention: false)
        } else if let g = Rx.groups(line, #"^(?:step\s*#?\s*)?(\d{1,2})\s*([.):\-–—])\s*(.+)$"#) {
            let hadStep = Rx.test(line, #"^step"#)
            let sep = g[1], rest = g[2]
            let adjacent = line.contains(g[1] + rest) // separator directly followed by text
            let nextIsDigit = rest.first?.isNumber ?? false
            var ok = false
            switch sep {
            case ".", ")":
                ok = !(sep == "." && nextIsDigit && adjacent)
            case ":":
                ok = !(nextIsDigit && adjacent) || hadStep
            default:
                ok = hadStep || (!nextIsDigit && isVerbStart(rest))
            }
            if ok, let n = Int(g[0]) { number = n; line = rest; bulleted = false }
        } else if let g = Rx.groups(line, #"^step\s*#?\s*(\d{1,2})\s+(.+)$"#), let n = Int(g[0]) {
            number = n; line = g[1]; bulleted = false
        } else if let g = Rx.groups(line, #"^(\d{1,2})\s+(\p{L}.*)$"#), isVerbStart(g[1]), let n = Int(g[0]) {
            number = n; line = g[1]; bulleted = false
        }

        line = strippingLeadingSymbols(line)
        let beforeTrailing = line
        line = strippingTrailingSymbols(line)
        let suffix = String(beforeTrailing.dropFirst(line.count))
        let colon = suffix.contains(":")
        line = Rx.replace(line, #"[ \t]{2,}"#, " ")
        // "15 minutes mins", "1 hour hr": recipe cards print the unit twice
        // (one copy is for screen readers) and both come along when copied.
        line = Rx.replace(line, #"\b(\d+\s*(?:minutes?|mins?))\s+(?:minutes?|mins?)\b"#, "$1")
        line = Rx.replace(line, #"\b(\d+\s*(?:hours?|hrs?|hr))\s+(?:hours?|hrs?|hr)\b"#, "$1")
        line = line.trimmingCharacters(in: .whitespaces)

        if line.isEmpty || !Rx.test(line, #"[\p{L}\p{N}]"#) { return nil }
        if matchesAny(line, Vocab.fluffPatterns) { return nil }

        return PLine(text: line, number: number, bulleted: bulleted, colon: colon, blankBefore: false, hasMention: hasMention)
    }

    private static func stripThreadMarker(_ line: String) -> String {
        // "1/ Preheat…" or "(1/5)" or "1/5 Preheat…" (not "1/2 cup flour").
        if let g = Rx.groups(line, #"^(\()?\s*(\d{1,2})\s*/\s*(\d{1,2})?\s*(\))?[\s:.\-–—]*(.*)$"#) {
            let paren = !g[0].isEmpty
            let closing = !g[3].isEmpty
            let n = Int(g[1]) ?? 0
            let mText = g[2]
            let rest = g[4]
            if mText.isEmpty, !paren {
                // "1/ Text": digit, slash, space.
                if line.range(of: #"^\d{1,2}/(?=\s|$)"#, options: .regularExpression) != nil { return rest }
                return line
            }
            guard let m = Int(mText) else { return line }
            if rest.isEmpty { return "" }
            if paren && closing { return rest }
            let fraction = "\(n)/\(m)"
            let firstWord = Rx.groups(rest, #"^([\p{L}]+)"#)?.first?.lowercased() ?? ""
            if Vocab.unitWords.contains(firstWord) { return line }
            if firstWord == "of" { return line }
            if isVerbStart(rest) { return n <= m ? rest : line }
            if Vocab.commonFractions.contains(fraction) { return line }
            if n <= m && m >= 3 { return rest }
        }
        return line
    }

    private static let keptLeading: Set<Character> = ["(", "[", "\"", "“", "'", "‘"]
    private static let keptTrailing: Set<Character> = [".", ")", "]", "!", "?", "\"", "”", "'", "’", "%", "°", "/"]

    private static func isContent(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    private static func strippingLeadingSymbols(_ line: String) -> String {
        var scalars = Substring(line).unicodeScalars
        while let first = scalars.first, !isContent(first), !keptLeading.contains(Character(first)) {
            scalars.removeFirst()
        }
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    private static func strippingTrailingSymbols(_ line: String) -> String {
        var scalars = Substring(line).unicodeScalars
        while let last = scalars.last, !isContent(last), !keptTrailing.contains(Character(last)) {
            scalars.removeLast()
        }
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Classification helpers

    static func matchesAny(_ text: String, _ patterns: [String]) -> Bool {
        patterns.contains { Rx.test(text, $0) }
    }

    static func wordCount(_ s: String) -> Int {
        s.split(whereSeparator: { $0.isWhitespace }).count
    }

    static func firstWord(_ s: String) -> String {
        Rx.groups(s.lowercased(), #"^[^\p{L}]*([\p{L}][\p{L}'’\-]*)"#)?.first ?? ""
    }

    static func isVerbStart(_ s: String) -> Bool {
        let w = firstWord(s)
        return Vocab.strictVerbs.contains(w)
    }

    static func isCand(_ lead: Form?, _ trailing: String?) -> Bool { lead != nil || trailing != nil }

    // MARK: Headers

    private static let ingKW = #"(?:the\s+|my\s+|your\s+|key\s+|all\s+)?(?:ingredients?(?:\s+(?:list|needed|you(?:'|’)?ll\s+need|you\s+need))?|what\s+you(?:'|’)?ll\s+need|what\s+you\s+need|you(?:'|’)?ll\s+need|you\s+will\s+need|you\s+need|here(?:'|’)?s\s+what\s+you(?:'|’)?ll\s+need|things\s+you(?:'|’)?ll\s+need|shopping\s+list|grocery\s+list)"#
    private static let methodKW = #"(?:the\s+|my\s+|easy\s+|simple\s+|quick\s+|cooking\s+|recipe\s+)?(?:method|directions?|instructions?|steps?|procedure|preparation|how\s+to\s+(?:make|cook|prepare)(?:\s+(?:it|this|them))?|how\s+it(?:'|’)?s\s+made)"#
    private static let notesKW = #"(?:pro\s+|chef(?:'|’)?s\s+)?(?:notes?|tips?|variations?|substitutions?|storage|serving\s+suggestions?)"#

    static func headerKind(_ text: String) -> (kind: HeaderKind, inline: String?, servings: Int?)? {
        for (kind, kw) in [(HeaderKind.ingredients, ingKW), (.method, methodKW), (.notes, notesKW)] {
            if let g = Rx.groups(text, "^\(kw)(\\s*\\(([^)]*)\\))?\\s*:?$") {
                return (kind, nil, servingsIn(g.last ?? ""))
            }
            if let g = Rx.groups(text, "^\(kw)(?:\\s*\\(([^)]*)\\))?\\s*:\\s*(\\S.*)$") {
                return (kind, g[1], servingsIn(g[0]))
            }
        }
        return nil
    }

    private static func servingsIn(_ s: String) -> Int? {
        guard let g = Rx.groups(s, #"(?:serves?|servings?|makes|for|feeds)\s*(\d{1,3})\b"#) else { return nil }
        return Int(g[0])
    }

    static func splitInlineList(_ s: String) -> [String] {
        var parts: [String] = []
        var depth = 0
        var current = ""
        for ch in s {
            if ch == "(" { depth += 1 }
            if ch == ")" { depth = max(0, depth - 1) }
            if (ch == "," || ch == ";" || ch == "•" || ch == "|") && depth == 0 {
                parts.append(current); current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current)
        return parts
            .map { Rx.replace($0.trimmingCharacters(in: .whitespaces), #"^and\s+"#) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) }
            .filter { !$0.isEmpty }
    }

    // MARK: Titles / sections

    static func isTitleCandidate(_ text: String) -> Bool {
        let words = wordCount(text)
        if text.count > 80 || words > 12 { return false }
        if text.contains("?") { return false }
        if text.hasSuffix("."), words > 5 { return false }
        if leadForm(text) != nil { return false }
        if Rx.test(text, #"^(?:i|we|my|so|today|this|here|these|just|ok|okay|hey|hi|guys|dear|if|when|why)\b"#) { return false }
        if headerKind(text) != nil { return false }
        return true
    }

    static func isTitleCase(_ text: String) -> Bool {
        let words = text.split(whereSeparator: { $0.isWhitespace }).filter { $0.count > 3 }
        guard !words.isEmpty else { return false }
        return words.allSatisfy { $0.first?.isUppercase == true }
    }

    static func cleanTitle(_ text: String) -> String {
        var t = text
        t = Rx.replace(t, #"^(?:recipe|new\s+recipe|thread)\s*[:\-–—]\s*"#)
        t = Rx.replace(t, #"\s*[\(\[]?\bthread\b[\)\]]?\s*$"#)
        t = Rx.replace(t, #"\s*[:\-–—]+\s*$"#)
        t = strippingTrailingSymbols(strippingLeadingSymbols(t))
        return t.isEmpty ? text : RecipeTitleCleaner.clean(t)
    }

    static func cleanSectionLabel(_ text: String) -> String {
        var t = Rx.replace(text, #"^for\s+(?:the|your)\s+"#)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        guard let first = t.first else { return text }
        return first.uppercased() + t.dropFirst()
    }

    static func stepText(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespaces)
        if let first = t.first, first.isLowercase { t = first.uppercased() + t.dropFirst() }
        return t
    }

    // MARK: Ingredients

    struct Form { var unitLed: Bool }

    private static let unitAlternation: String =
        Vocab.unitWords.sorted { $0.count > $1.count || ($0.count == $1.count && $0 < $1) }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")

    static let quantity = #"(?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?(?:\s*(?:-|–|to)\s*\d+(?:[.,]\d+)?)?(?:\s?[¼½¾⅓⅔⅛⅜⅝⅞])?|[¼½¾⅓⅔⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞])"#

    /// Quantity-first: "2 cups flour", "1/2 onion", "400g chicken", "a pinch of salt".
    static func leadForm(_ text: String) -> Form? {
        let t = numberize(text)
        guard let g = Rx.groups(t, "^(\(quantity))\\s*(.*)$") else { return nil }
        let q = g[0], r = g[1].trimmingCharacters(in: .whitespaces)
        guard !r.isEmpty else { return nil }
        guard let w = Rx.groups(r, #"^([\p{L}]+)"#)?.first?.lowercased() else { return nil }
        if Vocab.nonIngredientAfterNumber.contains(w) { return nil }
        if r.first == "°" || r.first == "º" { return nil }
        if (w == "f" || w == "c"), let value = Double(q), value >= 100 { return nil }
        let words = wordCount(r)
        let hasPeriodEnd = r.hasSuffix(".")
        if Vocab.unitWords.contains(w) {
            if words > 16 || (hasPeriodEnd && words > 10) || r.contains("?") { return nil }
            return Form(unitLed: true)
        }
        if Vocab.strictVerbs.contains(w) { return nil }
        if words > 7 || (hasPeriodEnd && words > 3) || r.contains("?") || r.contains("!") { return nil }
        return Form(unitLed: false)
    }

    /// Quantity-last: "Ginger    1 Tsp", "Honey - 5 tbsp" → "1 Tsp Ginger".
    static func trailingForm(_ text: String) -> String? {
        let pattern = "^([\\p{L}][\\p{L}'’\\- ,]{0,40}?)\\s*(?:[-–—:]\\s*|\\s+|\\.{2,}\\s*)(\(quantity)\\s*(?:\(unitAlternation)))\\.?$"
        guard let g = Rx.groups(text, pattern) else { return nil }
        let name = g[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,-–—:"))
        guard !name.isEmpty, wordCount(name) <= 5, !isVerbStart(name) else { return nil }
        return "\(g[1]) \(name)"
    }

    /// An ingredient with no quantity ("Salt", "Fresh basil") — only inside an
    /// Ingredients section, and only if it can't be a sentence.
    static func looksLikeBareIngredient(_ text: String, explicit: Bool, bulleted: Bool) -> Bool {
        let words = wordCount(text)
        guard words <= (explicit ? 5 : 3), !Rx.test(text, #"^\d"#) else { return false }
        if !explicit && !bulleted && words > 3 { return false }
        if text.hasSuffix(".") || text.hasSuffix("!") || text.hasSuffix("?") || text.contains(":") { return false }
        if headerKind(text) != nil { return false }
        let lowered = text.lowercased()
        let tokens = lowered.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).map(String.init)
        if tokens.contains(where: { Vocab.chatterWords.contains($0) }) { return false }
        if isInstructional(text) { return false }
        return true
    }

    static func normalizeIngredient(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespaces)
        t = Rx.replace(t, #"\.$"#)
        return numberize(t)
    }

    /// "two cloves garlic" → "2 cloves garlic", "a pinch of salt" → "1 pinch of
    /// salt", "half a cup" → "1/2 cup".
    static func numberize(_ text: String) -> String {
        guard let g = Rx.groups(text, #"^(a|an|one|two|three|four|five|six|seven|eight|nine|ten|twelve|half(?:\s+an?)?)\s+(.+)$"#),
              let first = Rx.groups(g[1], #"^([\p{L}]+)"#)?.first?.lowercased() else { return text }
        let w = g[0].lowercased().replacingOccurrences(of: " an", with: " a")
        let isUnit = Vocab.unitWords.contains(first)
        if w == "a" || w == "an" { return isUnit ? "1 " + g[1] : text }
        if w.hasPrefix("half") { return isUnit ? "1/2 " + g[1] : text }
        if let digit = Vocab.numberWords[w] { return digit + " " + g[1] }
        return text
    }

    // MARK: Steps

    private static let promoLead = #"^(?:make|try|save|grab|get|give|watch|follow|share|read|check|use|take)\s+(?:this|these|that|those|my|our|me|us|out|a\s+friend|code|the\s+(?:link|recipe\s+below))\b"#
    private static let leadWords = #"^(?:then|next|now|finally|lastly|first|firstly|secondly|second|third|meanwhile|after\s+that|once\s+done|and|also|so|okay|ok)\b[,:.\s]*"#
    private static let leadPhrase = #"^(?:in|on|to|once|when|while|after|before|for|using|with|over|at|until|if|as\s+soon\s+as|by)\b[^,.;:]{0,70},\s*"#
    private static let vesselLead = #"^(?:in|into|on|over|using)\s+(?:a|an|the)\s+(?:[\p{L}\-]+\s+){0,2}(?:bowl|pot|pan|skillet|saucepan|jar|dish|tray|sheet|oven|blender|processor|cooker|fryer|mixer|grill|wok)\b"#
    private static let phraseLead = #"^(?:(?:start|begin|continue)\s+by\b|make\s+sure\b|be\s+sure\s+to\b|don(?:'|’)?t\s+forget\b|remember\s+to\b|let\s+(?:it|them|the|your|everything|rest|cool|sit|stand)\b)"#

    /// Reads as a cooking instruction: starts (after "then", "in a bowl,"…)
    /// with a cooking verb. Deliberately narrow — a miss lands in notes.
    static func isInstructional(_ text: String) -> Bool {
        var s = text.trimmingCharacters(in: .whitespaces).lowercased()
        if Rx.test(s, promoLead) { return false }
        if Rx.test(s, phraseLead) || Rx.test(s, vesselLead) { return true }
        for _ in 0..<2 {
            s = Rx.replace(s, leadWords)
            s = Rx.replace(s, leadPhrase)
        }
        s = s.trimmingCharacters(in: .whitespaces)
        if Rx.test(s, promoLead) { return false }
        if Rx.test(s, phraseLead) || Rx.test(s, vesselLead) { return true }
        let words = s.split(whereSeparator: { $0.isWhitespace }).map { w in
            String(w).trimmingCharacters(in: CharacterSet.letters.inverted)
        }
        guard let first = words.first, !first.isEmpty else { return false }
        if Rx.test(first, #"^(?:i|we|my|our|it|this|these|that|they|you|he|she|there|here|what|who|how|why)$"#) { return false }
        if Vocab.softVerbs.contains(first) {
            guard words.count >= 3 else { return false }
            if Vocab.foodSoft.contains(first) { return Vocab.foodSoftNext.contains(words[1]) }
            return Vocab.softNext.contains(words[1])
        }
        guard Vocab.verbs.contains(first) else { return false }
        return true
    }
}
