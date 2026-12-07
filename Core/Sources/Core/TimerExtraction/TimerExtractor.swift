import Foundation

/// Scans a recipe step's text for durations — "20 minutes," "1 hr 15 min,"
/// "8 to 10 minutes," "1.5 hours," "1 1/2 hours," "1½ hours," "half an
/// hour" — and turns them into tappable timer chips (spec §5.5).
/// A range ("8-10 minutes") becomes a single `TimerSpec` with both a low and
/// high preset rather than two separate timers.
public struct TimerExtractor: Sendable {
    public init() {}

    /// A quantity: "1.5", "1 1/2", "1½", "1 ½", "½", "1/2", "2".
    /// Parsed with `FractionParser.parseValue`. The look-behind stops a match
    /// from starting inside another number (the "5" of "1.5", the "2" of "1/2").
    private static let number =
        #"(?<![\d.,/])(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?\s?[¼½¾⅓⅔⅛⅜⅝⅞]|\d+\.\d+|[¼½¾⅓⅔⅛⅜⅝⅞]|\d+)"#
    private static let hourUnit = #"(?:hours?|hrs?\.?|hr)"#
    private static let minuteUnit = #"(?:minutes?|mins?\.?|min)"#
    private static let secondUnit = #"(?:seconds?|secs?\.?|sec)"#
    private static let anyUnit = #"(hours?|hrs?|hr|minutes?|mins?|min|seconds?|secs?|sec)\b"#
    /// Optional joiner between the two halves of a compound duration:
    /// "1 hour 30 minutes", "1 hour, 30 minutes", "1 hour and 30 minutes".
    private static let joiner = #"\s*,?\s*(?:and\s+)?"#

    private static let compoundPattern = regex(
        number + #"\s*"# + hourUnit + joiner + number + #"\s*"# + minuteUnit + #"\b"#
    )
    private static let minuteSecondPattern = regex(
        number + #"\s*"# + minuteUnit + joiner + number + #"\s*"# + secondUnit + #"\b"#
    )
    /// "1 and a half hours", "an hour and a half", "2 hours and a half".
    private static let andAHalfPattern = regex(
        #"(?:(?<![\d.,/])(\d+)|\b(an?|one))\s+(?:and\s+a\s+half\s+(hours?|minutes?)|(hours?|minutes?)\s+and\s+a\s+half)\b"#
    )
    /// "half an hour", "a half hour", "half hour", "a quarter hour", "quarter of an hour".
    private static let fractionWordPattern = regex(
        #"\b(?:(half)\s+(?:an?\s+)?|an?\s+(half)\s+|(?:an?\s+)?(quarter)\s+(?:of\s+)?(?:an?\s+)?)(hour|minute)\b"#
    )
    /// "an hour", "a minute". Lower priority than the patterns above.
    private static let articlePattern = regex(#"\b(an?)\s+(hour|minute)\b"#)
    private static let rangePattern = regex(
        number + #"\s*(?:-|–|to)\s*"# + number + #"\s*"# + anyUnit
    )
    private static let singlePattern = regex(number + #"\s*"# + anyUnit)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    public func extractTimers(from text: String) -> [TimerSpec] {
        let full = NSRange(text.startIndex..., in: text)
        var accepted: [(range: NSRange, spec: TimerSpec)] = []

        func run(_ pattern: NSRegularExpression, _ build: (NSTextCheckingResult) -> TimerSpec?) {
            for match in pattern.matches(in: text, range: full) {
                guard !overlaps(match.range, accepted.map(\.range)) else { continue }
                guard let spec = build(match) else { continue }
                accepted.append((match.range, spec))
            }
        }

        run(Self.compoundPattern) { compoundSpec(for: $0, in: text, bigUnit: 3600, smallUnit: 60) }
        run(Self.minuteSecondPattern) { compoundSpec(for: $0, in: text, bigUnit: 60, smallUnit: 1) }
        run(Self.andAHalfPattern) { andAHalfSpec(for: $0, in: text) }
        run(Self.rangePattern) { rangeSpec(for: $0, in: text) }
        run(Self.singlePattern) { singleSpec(for: $0, in: text) }
        run(Self.fractionWordPattern) { fractionWordSpec(for: $0, in: text) }
        run(Self.articlePattern) { articleSpec(for: $0, in: text) }

        // A zero-length duration ("0 minutes") is never a usable timer.
        return accepted.sorted { $0.range.location < $1.range.location }.map(\.spec).filter { $0.seconds > 0 }
    }

    private func string(_ match: NSTextCheckingResult, _ group: Int, in text: String) -> String? {
        let range = match.range(at: group)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange])
    }

    private func value(_ match: NSTextCheckingResult, _ group: Int, in text: String) -> Double? {
        string(match, group, in: text).flatMap(FractionParser.parseValue)
    }

    private func seconds(_ amount: Double, _ unitSeconds: Int) -> Int {
        Int((amount * Double(unitSeconds)).rounded())
    }

    private func fullLabel(_ match: NSTextCheckingResult, in text: String) -> String? {
        guard let range = Range(match.range, in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespaces)
    }

    private func compoundSpec(for match: NSTextCheckingResult, in text: String, bigUnit: Int, smallUnit: Int) -> TimerSpec? {
        guard let big = value(match, 1, in: text),
              let small = value(match, 2, in: text),
              let label = fullLabel(match, in: text) else { return nil }
        return TimerSpec(label: label, seconds: seconds(big, bigUnit) + seconds(small, smallUnit))
    }

    private func andAHalfSpec(for match: NSTextCheckingResult, in text: String) -> TimerSpec? {
        let whole: Double
        if let digits = string(match, 1, in: text), let parsed = Double(digits) {
            whole = parsed
        } else if string(match, 2, in: text) != nil {
            whole = 1
        } else {
            return nil
        }
        guard let unit = string(match, 3, in: text) ?? string(match, 4, in: text),
              let label = fullLabel(match, in: text) else { return nil }
        return TimerSpec(label: label, seconds: seconds(whole + 0.5, Self.secondsPerUnit(unit)))
    }

    private func fractionWordSpec(for match: NSTextCheckingResult, in text: String) -> TimerSpec? {
        let fraction: Double = string(match, 3, in: text) != nil ? 0.25 : 0.5
        guard let unit = string(match, 4, in: text), let label = fullLabel(match, in: text) else { return nil }
        return TimerSpec(label: label, seconds: seconds(fraction, Self.secondsPerUnit(unit)))
    }

    private func articleSpec(for match: NSTextCheckingResult, in text: String) -> TimerSpec? {
        guard let unit = string(match, 2, in: text), let label = fullLabel(match, in: text) else { return nil }
        return TimerSpec(label: label, seconds: Self.secondsPerUnit(unit))
    }

    private func rangeSpec(for match: NSTextCheckingResult, in text: String) -> TimerSpec? {
        guard let low = value(match, 1, in: text),
              let high = value(match, 2, in: text),
              let unit = string(match, 3, in: text),
              let label = fullLabel(match, in: text) else { return nil }
        let unitSeconds = Self.secondsPerUnit(unit)
        let lowSeconds = seconds(low, unitSeconds)
        let highSeconds = seconds(high, unitSeconds)
        guard highSeconds > lowSeconds else {
            // "1-1 hour" or a reversed range: treat as a single duration.
            return TimerSpec(label: label, seconds: max(lowSeconds, highSeconds))
        }
        return TimerSpec(label: label, seconds: lowSeconds, rangeMaxSeconds: highSeconds)
    }

    private func singleSpec(for match: NSTextCheckingResult, in text: String) -> TimerSpec? {
        guard let amount = value(match, 1, in: text),
              let unit = string(match, 2, in: text),
              let label = fullLabel(match, in: text) else { return nil }
        return TimerSpec(label: label, seconds: seconds(amount, Self.secondsPerUnit(unit)))
    }

    private func overlaps(_ range: NSRange, _ existing: [NSRange]) -> Bool {
        existing.contains { NSIntersectionRange($0, range).length > 0 }
    }

    private static func secondsPerUnit(_ token: String) -> Int {
        let normalized = token.lowercased()
        if normalized.hasPrefix("h") { return 3600 }
        if normalized.hasPrefix("m") { return 60 }
        return 1
    }
}
