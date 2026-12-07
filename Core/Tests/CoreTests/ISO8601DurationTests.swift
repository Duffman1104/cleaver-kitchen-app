import Testing
@testable import Core

@Suite("ISO8601Duration")
struct ISO8601DurationTests {
    @Test("minutes only")
    func minutesOnly() {
        #expect(ISO8601Duration.minutes(from: "PT20M") == 20)
    }

    @Test("hours and minutes")
    func hoursAndMinutes() {
        #expect(ISO8601Duration.minutes(from: "PT1H15M") == 75)
    }

    @Test("hours only")
    func hoursOnly() {
        #expect(ISO8601Duration.minutes(from: "PT2H") == 120)
    }

    @Test("with explicit zero components")
    func explicitZeroComponents() {
        #expect(ISO8601Duration.minutes(from: "P0DT0H45M0S") == 45)
    }

    @Test("nil input")
    func nilInput() {
        #expect(ISO8601Duration.minutes(from: nil) == nil)
    }

    @Test("empty string")
    func emptyString() {
        #expect(ISO8601Duration.minutes(from: "") == nil)
    }

    @Test("garbage string")
    func garbageString() {
        #expect(ISO8601Duration.minutes(from: "twenty minutes") == nil)
    }
}
