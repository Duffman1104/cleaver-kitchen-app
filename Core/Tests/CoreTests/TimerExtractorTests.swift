import Testing
@testable import Core

@Suite("TimerExtractor")
struct TimerExtractorTests {
    let extractor = TimerExtractor()

    @Test("simple minutes")
    func simpleMinutes() {
        let timers = extractor.extractTimers(from: "Bake for 20 minutes, until golden.")
        #expect(timers.count == 1)
        #expect(timers[0].seconds == 20 * 60)
        #expect(timers[0].rangeMaxSeconds == nil)
    }

    @Test("range becomes low/high presets")
    func rangeMinutes() {
        let timers = extractor.extractTimers(from: "Simmer, stirring occasionally, for 8 to 10 minutes.")
        #expect(timers.count == 1)
        #expect(timers[0].seconds == 8 * 60)
        #expect(timers[0].rangeMaxSeconds == 10 * 60)
        #expect(timers[0].isRange)
    }

    @Test("hyphenated range")
    func hyphenatedRange() {
        let timers = extractor.extractTimers(from: "Roast for 20-30 min, flipping halfway.")
        #expect(timers.count == 1)
        #expect(timers[0].seconds == 20 * 60)
        #expect(timers[0].rangeMaxSeconds == 30 * 60)
    }

    @Test("compound hours and minutes")
    func compoundHoursMinutes() {
        let timers = extractor.extractTimers(from: "Let rest 1 hr 15 min before slicing.")
        #expect(timers.count == 1)
        #expect(timers[0].seconds == (1 * 3600) + (15 * 60))
        #expect(timers[0].rangeMaxSeconds == nil)
    }

    @Test("compound with full words")
    func compoundFullWords() {
        let timers = extractor.extractTimers(from: "Braise for 1 hour 30 minutes.")
        #expect(timers.count == 1)
        #expect(timers[0].seconds == (1 * 3600) + (30 * 60))
    }

    @Test("seconds")
    func seconds() {
        let timers = extractor.extractTimers(from: "Toast the spices for 45 seconds until fragrant.")
        #expect(timers.count == 1)
        #expect(timers[0].seconds == 45)
    }

    @Test("no duration present")
    func noDuration() {
        let timers = extractor.extractTimers(from: "Season with salt and pepper to taste.")
        #expect(timers.isEmpty)
    }

    @Test("does not false-positive on unrelated numbers")
    func noFalsePositiveOnTemperature() {
        let timers = extractor.extractTimers(from: "Preheat the oven to 350 degrees F.")
        #expect(timers.isEmpty)
    }

    @Test("multiple independent durations in one step")
    func multipleDurations() {
        let timers = extractor.extractTimers(from: "Simmer for 8 to 10 minutes, then let rest for 5 minutes.")
        #expect(timers.count == 2)
        #expect(timers[0].seconds == 8 * 60)
        #expect(timers[0].rangeMaxSeconds == 10 * 60)
        #expect(timers[1].seconds == 5 * 60)
        #expect(timers[1].rangeMaxSeconds == nil)
    }

    // MARK: CK-01 decimals, fractions, "and", and word durations

    @Test("CK-01 audit rows", arguments: [
        ("Simmer for 1.5 hours", 5400),
        ("Bake 1 1/2 hours", 5400),
        ("Rest 2 1/2 minutes", 150),
        ("Roast 1½ hours", 5400),
        ("Roast 1 ½ hours", 5400),
        ("Cook 1 hour and 30 minutes", 5400),
        ("Cook 1 hour, 30 minutes", 5400),
        ("Let it rise for half an hour.", 1800),
        ("Chill for a half hour.", 1800),
        ("Bake for an hour.", 3600),
        ("Braise for an hour and a half.", 5400),
        ("Braise for 2 and a half hours.", 9000),
        ("Steep 1/2 hour", 1800),
        ("Rest for a quarter of an hour", 900),
        ("Microwave 1 minute 30 seconds", 90),
        ("Bake 0.75 hours", 2700),
    ])
    func ck01Rows(text: String, seconds: Int) {
        let timers = extractor.extractTimers(from: text)
        #expect(timers.count == 1, "\(text) → \(timers.map(\.seconds))")
        #expect(timers.first?.seconds == seconds, "\(text)")
        #expect(timers.first?.rangeMaxSeconds == nil)
    }

    @Test("fractional range")
    func fractionalRange() {
        let timers = extractor.extractTimers(from: "Bake 1 to 1 1/2 hours.")
        #expect(timers.count == 1)
        #expect(timers.first?.seconds == 3600)
        #expect(timers.first?.rangeMaxSeconds == 5400)
    }

    @Test("an article without a time unit is not a timer")
    func articleWithoutUnit() {
        #expect(extractor.extractTimers(from: "Add an egg and a minced onion.").isEmpty)
        #expect(extractor.extractTimers(from: "Cut into 1/2 inch pieces.").isEmpty)
    }

    @Test("minute-only fraction words")
    func halfMinute() {
        let timers = extractor.extractTimers(from: "Whisk for half a minute.")
        #expect(timers.first?.seconds == 30)
    }
}
