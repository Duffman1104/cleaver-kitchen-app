import Foundation

/// Plain-value view of a recipe step for `CookPlanDishBuilder` (keeps the
/// builder testable without SwiftData).
public struct CookPlanRecipeStep: Hashable, Sendable {
    public var text: String
    public var timers: [TimerSpec]

    public init(text: String, timers: [TimerSpec] = []) {
        self.text = text
        self.timers = timers
    }
}

/// Turns a recipe's steps into `CookPlanDishInput`s: picks a duration for each
/// step and classifies it as active (hands-on) or passive (oven, simmer, rest).
///
/// Duration, in priority order:
/// 1. A timer stored on the step (`Step.timers`), else one found in the step
///    text by `TimerExtractor`. If a step has several, the **longest** wins
///    (text like "simmer 20 minutes, stirring every 5" must not sum to 25).
///    A range ("8 to 10 minutes") uses its upper bound.
/// 2. "Preheat …" steps: 10 minutes, passive.
/// 3. Untimed passive steps ("bake until golden"): whatever is left of the
///    recipe's `cookMinutes` after the timed steps, split evenly (10 minutes
///    if the recipe has no cook time, or nothing is left).
/// 4. Untimed active steps: 2 / 3 / 5 minutes by how wordy the step is, then
///    scaled (0.5x…2x) toward the recipe's `prepMinutes` when it is known.
///
/// Steps whose text is empty or whitespace are skipped (they would show up as
/// blank rows and blank notifications). A recipe left with no usable steps
/// still becomes one placeholder step ("Make <title>"), sized from the
/// recipe's prep + cook minutes (10 minutes if unknown), so the dish is never
/// silently dropped from the plan.
public struct CookPlanDishBuilder: Sendable {
    public static let preheatSeconds = 10 * 60
    public static let fallbackPassiveSeconds = 10 * 60
    public static let minimumStepSeconds = 30
    public static let placeholderStepSeconds = 10 * 60
    public static let untitledDishName = "Untitled recipe"

    private let extractor = TimerExtractor()

    public init() {}

    public func dish(
        id: UUID = UUID(),
        title: String,
        prepMinutes: Int? = nil,
        cookMinutes: Int? = nil,
        steps rawSteps: [CookPlanRecipeStep]
    ) -> CookPlanDishInput {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let dishName = name.isEmpty ? Self.untitledDishName : name
        let steps = rawSteps.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if steps.isEmpty {
            let known = max(0, prepMinutes ?? 0) + max(0, cookMinutes ?? 0)
            let seconds = known > 0 ? known * 60 : Self.placeholderStepSeconds
            return CookPlanDishInput(
                id: id,
                name: dishName,
                steps: [CookPlanStepInput(text: "Make \(dishName)", durationSeconds: seconds, kind: .active)]
            )
        }

        struct Draft {
            var text: String
            var kind: CookStepKind
            var seconds: Int?      // nil = needs a fallback
            var timer: TimerSpec?
            var isMakeAhead = false
        }

        var drafts: [Draft] = steps.map { step in
            let text = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let timers = step.timers.isEmpty ? extractor.extractTimers(from: text) : step.timers
            let longest = timers.max { Self.scheduledSeconds($0) < Self.scheduledSeconds($1) }
            let lower = text.lowercased()
            let makeAhead = Self.isMakeAhead(lower, seconds: longest.map(Self.scheduledSeconds))
            if makeAhead {
                let seconds = min(Self.makeAheadCapSeconds, longest?.seconds ?? Self.overnightSeconds)
                return Draft(text: text, kind: .passive, seconds: max(seconds, longest == nil ? Self.overnightSeconds : 0), timer: longest, isMakeAhead: true)
            }
            if let longest {
                var kind: CookStepKind = Self.isPassive(lower) ? .passive : .active
                var seconds = Self.scheduledSeconds(longest)
                // Nobody stirs for 3 hours: a long "active" step is really hands-off.
                if kind == .active, seconds > Self.activeCapSeconds { kind = .passive }
                seconds = min(seconds, Self.passiveCapSeconds)
                return Draft(text: text, kind: kind, seconds: seconds, timer: longest)
            }
            if Self.isPreheat(lower) {
                return Draft(text: text, kind: .passive, seconds: Self.preheatSeconds, timer: nil)
            }
            return Draft(text: text, kind: Self.isPassive(lower) ? .passive : .active, seconds: nil, timer: nil)
        }

        // Untimed passive steps share what's left of the cook time.
        let untimedPassive = drafts.indices.filter { drafts[$0].seconds == nil && drafts[$0].kind == .passive }
        if !untimedPassive.isEmpty {
            let timedPassiveTotal = drafts.filter { $0.kind == .passive }.compactMap(\.seconds).reduce(0, +)
            var each = Self.fallbackPassiveSeconds
            if let cookMinutes, cookMinutes > 0 {
                let remaining = cookMinutes * 60 - timedPassiveTotal
                if remaining >= 60 * untimedPassive.count {
                    each = remaining / untimedPassive.count
                }
            }
            for index in untimedPassive { drafts[index].seconds = each }
        }

        // Untimed active steps: wordiness heuristic, nudged toward prep time.
        let untimedActive = drafts.indices.filter { drafts[$0].seconds == nil }
        if !untimedActive.isEmpty {
            let base = untimedActive.map { Self.heuristicActiveSeconds(for: drafts[$0].text) }
            var scale = 1.0
            if let prepMinutes, prepMinutes > 0 {
                let timedActive = drafts.filter { $0.kind == .active }.compactMap(\.seconds).reduce(0, +)
                let budget = Double(prepMinutes * 60 - timedActive)
                let baseTotal = Double(base.reduce(0, +))
                if budget > 0, baseTotal > 0 { scale = min(2.0, max(0.5, budget / baseTotal)) }
            }
            for (offset, index) in untimedActive.enumerated() {
                let scaled = Double(base[offset]) * scale
                // Round to the nearest 30 s so the timeline stays readable.
                drafts[index].seconds = max(60, Int((scaled / 30).rounded()) * 30)
            }
        }

        // Preheating belongs to the day of: a preheat before an overnight
        // chill moves to just before the first oven step after the chill.
        if let lastAhead = drafts.lastIndex(where: \.isMakeAhead) {
            let early = drafts.indices.filter { $0 < lastAhead && Self.isPreheat(drafts[$0].text.lowercased()) && !drafts[$0].isMakeAhead }
            if !early.isEmpty {
                let moved = early.map { drafts[$0] }
                for i in early.reversed() { drafts.remove(at: i) }
                let newLast = lastAhead - early.count
                let ovenWords = ["bake", "roast", "oven", "broil"]
                let target = drafts.indices.first { $0 > newLast && ovenWords.contains(where: drafts[$0].text.lowercased().contains) } ?? (newLast + 1)
                drafts.insert(contentsOf: moved, at: min(target, drafts.count))
            }
        }

        let inputs = drafts.map {
            CookPlanStepInput(
                text: $0.text,
                durationSeconds: max(Self.minimumStepSeconds, $0.seconds ?? 0),
                kind: $0.kind,
                timer: $0.timer,
                isMakeAhead: $0.isMakeAhead
            )
        }
        return CookPlanDishInput(id: id, name: dishName, steps: inputs)
    }

    // MARK: - Heuristics

    /// Regular steps use the high end of a range (safer for doneness).
    /// Make-ahead steps use the low end instead (see `dish`), so an
    /// "8 to 24 hours" chill schedules 8 hours, not 24.
    static func scheduledSeconds(_ timer: TimerSpec) -> Int {
        timer.rangeMaxSeconds ?? timer.seconds
    }

    public static let overnightSeconds = 8 * 3600
    public static let makeAheadCapSeconds = 24 * 3600
    public static let passiveCapSeconds = 12 * 3600
    public static let activeCapSeconds = 45 * 60

    private static let makeAheadPhrases = [
        "overnight", "night before", "the day before", "a day ahead", "day ahead", "make ahead", "make-ahead",
        "up to 24 hours", "up to 2 days", "up to 1 day", "up to a day", "up to 3 days", "up to 48 hours",
        // L10N-ES (Spanish recipes, incl. the Spanish sample menus)
        "la noche anterior", "el día anterior", "un día antes", "con anticipación", "toda la noche",
    ]
    // "set" only as a wait ("until set", "so the filling sets"): a bare "set"
    // also matched "Set the turkey on a rack…", which made the Thanksgiving
    // sample's 2 h 45 min roast a make-ahead step and moved "Heat the oven"
    // after it on the timeline (found while checking the Spanish sample).
    private static let longRestMarkers = [
        "refrigerate", "chill", "marinate", "marinade", "rise", "proof", "freeze", "soak", "brine", "cure", "rest",
        "sets", "let set", "until set", "to set", "set up", "set until", "set for", "set overnight",
        // L10N-ES
        "refrigera ", "refrigéra", "enfría", "enfriar", "marinar", "marina el", "marina la", "leude", "congela ", "congéla", "remoja", "reposa", "cuaje",
    ]

    /// A hands-off step long or explicit enough to do ahead: "refrigerate
    /// overnight", "chill at least 8 hours", "marinate up to 24 hours".
    static func isMakeAhead(_ lowercased: String, seconds: Int?) -> Bool {
        if makeAheadPhrases.contains(where: { lowercased.contains($0) }) { return true }
        if let seconds, seconds >= 2 * 3600, longRestMarkers.contains(where: { lowercased.contains($0) }) { return true }
        return false
    }

    static func heuristicActiveSeconds(for text: String) -> Int {
        let words = text.split { $0.isWhitespace }.count
        switch words {
        case ..<9: return 2 * 60
        case ..<21: return 3 * 60
        default: return 5 * 60
        }
    }

    private static let preheatMarkers = [
        "preheat", "pre-heat", "heat the oven", "heat oven", "heat your oven", "heat the grill", "heat the broiler",
        // L10N-ES
        "precalienta", "calienta el horno", "calentar el horno", "calienta la parrilla",
    ]

    static func isPreheat(_ lowercased: String) -> Bool {
        preheatMarkers.contains { lowercased.contains($0) }
    }

    /// Verbs after which the cook is free to do something else.
    private static let passiveMarkers = [
        "bake", "roast", "simmer", "rest ", "rest,", "rest.", "let rest", "let stand", "let sit", "stand for",
        "chill", "refrigerate", "freeze", "marinate", "marinade", "cool ", "cool,", "cool.", "proof", "let rise", "rise ",
        "steep", "soak", "braise", "slow cook", "slow-cook", "pressure cook", "boil", "cook in the oven",
        "set aside", "sit for", "reduce heat and cook", "cover and cook",
        // L10N-ES
        "hornea", "hierve", "hervir", "ebullición", "a fuego lento", "deja reposar", "reposa ", "deja enfriar", "enfría ", "refrigera ", "refrigéra",
        "congela ", "congéla", "deja marinar", "marina el", "marina la", "deja leudar", "remoja", "cocina tapado", "tapa y cocina",
    ]

    /// Hands-on verbs: a step built from these is Active even if it ends
    /// with "set aside" or "let cool".
    private static let handsOnVerbs = [
        "grease", "layer", "sprinkle", "chop", "dice", "slice", "mince", "mix", "whisk", "stir", "pour",
        "spread", "assemble", "combine", "toss", "knead", "roll", "shape", "fold", "beat", "brush",
        "season", "cut", "peel", "grate", "shred", "tear", "crumble", "arrange", "drizzle", "top ", "stuff",
        "fill", "measure", "line ", "dredge", "coat",
        // L10N-ES (matched at the start of a word, like the English ones)
        "engrasa", "espolvorea", "pica", "corta", "córta", "mezcla", "bate", "revuelve", "vierte", "unta", "úntal",
        "extiende", "combina", "amasa", "pela", "ralla", "acomoda", "rocía", "rellena", "sazona", "barniza", "forra",
        "machaca",
    ]
    /// Waits that make a step hands-off even when it also has hands-on verbs.
    private static let strongPassiveMarkers = [
        "bake", "roast", "simmer", "chill", "refrigerate", "freeze", "marinate", "proof", "let rise",
        "let rest", "let stand", "let sit", "steep", "soak", "braise", "slow cook", "slow-cook",
        "pressure cook", "cook in the oven", "cover and cook", "reduce heat and cook",
        // L10N-ES
        "hornea", "a fuego lento", "deja reposar", "deja enfriar", "refrigera ", "refrigéra", "congela ", "congéla",
        "deja marinar", "marina el", "marina la", "deja leudar", "remoja", "cocina tapado", "tapa y cocina",
    ]

    static func isPassive(_ lowercased: String) -> Bool {
        if isPreheat(lowercased) && !hasHandsOnVerb(lowercased) { return true }
        let padded = lowercased + " "
        if hasHandsOnVerb(lowercased) {
            return strongPassiveMarkers.contains { padded.contains($0) }
        }
        return passiveMarkers.contains { padded.contains($0) }
    }

    static func hasHandsOnVerb(_ lowercased: String) -> Bool {
        let words = " " + lowercased.replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: ".", with: " ") + " "
        return handsOnVerbs.contains { words.contains(" " + $0) }
    }
}
