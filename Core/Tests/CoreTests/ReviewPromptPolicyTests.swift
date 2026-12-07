import Foundation
import Testing
@testable import Core

@Suite("ReviewPromptPolicy")
struct ReviewPromptPolicyTests {
    private func makeDefaults() -> UserDefaults {
        let name = "ReviewPromptPolicyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    /// Midday GMT so a same-day offset of several hours stays on one date.
    private var day0: Date {
        calendar.date(from: DateComponents(year: 2023, month: 11, day: 14, hour: 12))!
    }

    private func date(days offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: day0)!
    }

    /// Policy with `launches` launches on distinct days, starting at `day0`.
    private func policy(launches: Int, imports: Int = 0, cooking: Int = 0) -> ReviewPromptPolicy {
        let policy = ReviewPromptPolicy(defaults: makeDefaults())
        for index in 0..<launches {
            policy.recordLaunch(at: date(days: index), calendar: calendar)
        }
        for _ in 0..<imports { policy.recordSuccessfulImport() }
        for _ in 0..<cooking { policy.recordFinishedCooking() }
        return policy
    }

    @Test("recordLaunch stamps a unique usage day and counts launches")
    func launchRecordsUsageDays() {
        let policy = ReviewPromptPolicy(defaults: makeDefaults())
        policy.recordLaunch(at: day0, calendar: calendar)
        policy.recordLaunch(at: day0.addingTimeInterval(3600), calendar: calendar)
        #expect(policy.launchCount == 2)
        #expect(policy.usageDayCount == 1)
        policy.recordLaunch(at: date(days: 1), calendar: calendar)
        #expect(policy.launchCount == 3)
        #expect(policy.usageDayCount == 2)
        #expect(policy.usageDayStamps == [
            ReviewPromptPolicy.dayStamp(day0, calendar: calendar),
            ReviewPromptPolicy.dayStamp(date(days: 1), calendar: calendar)
        ])
    }

    @Test("never on the first launch, even with two usage days pre-stamped")
    func neverOnFirstLaunch() {
        let policy = ReviewPromptPolicy(defaults: makeDefaults())
        policy.recordUsageDay(at: date(days: -1), calendar: calendar)
        policy.recordLaunch(at: day0, calendar: calendar)
        policy.recordFinishedCooking()
        #expect(policy.launchCount == 1)
        #expect(policy.usageDayCount == 2)
        #expect(!policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.7.0", now: day0, calendar: calendar))
        #expect(policy.lastRequestedVersion == nil)
        policy.recordLaunch(at: date(days: 1), calendar: calendar)
        #expect(policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.7.0", now: date(days: 1), calendar: calendar))
    }

    @Test("two launches on the same day are not enough")
    func requiresTwoDistinctUsageDays() {
        let policy = ReviewPromptPolicy(defaults: makeDefaults())
        policy.recordLaunch(at: day0, calendar: calendar)
        policy.recordLaunch(at: day0.addingTimeInterval(8 * 3600), calendar: calendar)
        policy.recordFinishedCooking()
        #expect(policy.launchCount == 2)
        #expect(policy.usageDayCount == 1)
        #expect(!policy.isEligible(for: .finishedCooking, appVersion: "2.7.0", now: day0, calendar: calendar))
    }

    @Test("finishing cooking on the second day of use asks, once per version")
    func finishedCookingAsksOncePerVersion() {
        let policy = policy(launches: 2, cooking: 1)
        let now = date(days: 1)
        #expect(policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.7.0", now: now, calendar: calendar))
        #expect(policy.lastRequestedVersion == "2.7.0")
        #expect(policy.lastRequestedAt == now)
        policy.recordFinishedCooking()
        #expect(!policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.7.0", now: now, calendar: calendar), "never twice in one version")
    }

    @Test("a new version may ask only after 120 days")
    func newVersionWaitsOneHundredTwentyDays() {
        let policy = policy(launches: 2, cooking: 1)
        let first = date(days: 1)
        #expect(policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.7.0", now: first, calendar: calendar))
        policy.recordFinishedCooking()
        #expect(!policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.8.0", now: date(days: 1 + 119), calendar: calendar), "119 days is too soon")
        #expect(policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.8.0", now: date(days: 1 + 120), calendar: calendar))
    }

    @Test("the 3rd successful import asks; the first two do not")
    func thirdImportAsks() {
        let policy = policy(launches: 2, imports: 2)
        let now = date(days: 1)
        #expect(!policy.isEligible(for: .successfulImport, appVersion: "2.7.0", now: now, calendar: calendar))
        #expect(policy.recordSuccessfulImport() == 3)
        #expect(policy.consumeReviewRequest(for: .successfulImport, appVersion: "2.7.0", now: now, calendar: calendar))
        #expect(policy.lastRequestedVersion == "2.7.0")
        policy.recordSuccessfulImport()
        #expect(!policy.consumeReviewRequest(for: .successfulImport, appVersion: "2.7.0", now: now, calendar: calendar))
    }

    @Test("imports below 3 never ask even when cooking would")
    func importsNeedThree() {
        let policy = policy(launches: 2, imports: 2, cooking: 1)
        let now = date(days: 1)
        #expect(!policy.isEligible(for: .successfulImport, appVersion: "2.7.0", now: now, calendar: calendar))
        #expect(policy.isEligible(for: .finishedCooking, appVersion: "2.7.0", now: now, calendar: calendar))
    }

    @Test("a cooking-session error blocks that finish, not a later one")
    func neverAfterErrorInSession() {
        let policy = policy(launches: 2, cooking: 1)
        let start = date(days: 1)
        #expect(!policy.consumeReviewRequest(
            for: .finishedCooking,
            appVersion: "2.7.0",
            now: start,
            calendar: calendar,
            sessionStartedAt: start,
            sessionHadError: true
        ))
        policy.recordError(at: start.addingTimeInterval(60))
        #expect(!policy.consumeReviewRequest(
            for: .finishedCooking,
            appVersion: "2.7.0",
            now: start,
            calendar: calendar,
            sessionStartedAt: start,
            sessionHadError: false
        ))
        // An error before this session started doesn't block it.
        #expect(policy.consumeReviewRequest(
            for: .finishedCooking,
            appVersion: "2.7.0",
            now: start,
            calendar: calendar,
            sessionStartedAt: start.addingTimeInterval(120),
            sessionHadError: false
        ))
    }

    @Test("a session error does not block the import trigger")
    func importIgnoresCookingSessionError() {
        let policy = policy(launches: 2, imports: 3)
        let start = date(days: 1)
        policy.recordError(at: start)
        #expect(policy.isEligible(
            for: .successfulImport,
            appVersion: "2.7.0",
            now: start,
            calendar: calendar,
            sessionStartedAt: start,
            sessionHadError: true
        ))
    }

    @Test("recordFinishedSession still tracks 2+ dish Cook Together plans")
    func finishedSessionCompatibility() {
        let policy = policy(launches: 1)
        #expect(policy.recordFinishedSession(dishCount: 1) == 0)
        #expect(policy.completedCookingCount == 1)
        #expect(policy.completedSessions == 0)
        #expect(policy.recordFinishedSession(dishCount: 0) == 0)
        #expect(policy.completedCookingCount == 2)
        #expect(policy.recordFinishedSession(dishCount: 2) == 1)
        #expect(policy.completedSessions == 1)
        #expect(policy.completedCookingCount == 3)
    }

    @Test("legacy lastRequestedVersion without a date is backfilled on launch")
    func backfillsMissingRequestDate() {
        let defaults = makeDefaults()
        defaults.set("2.6.0", forKey: "engagement.reviewRequestedForVersion")
        let policy = ReviewPromptPolicy(defaults: defaults)
        policy.recordLaunch(at: day0, calendar: calendar)
        policy.recordLaunch(at: date(days: 1), calendar: calendar)
        #expect(policy.lastRequestedAt == day0)
        #expect(!policy.isEligible(for: .finishedCooking, appVersion: "2.7.0", now: date(days: 119), calendar: calendar))
        policy.recordFinishedCooking()
        #expect(policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.7.0", now: date(days: 120), calendar: calendar))
    }

    @Test("empty app version is never eligible; isEligible has no side effects; reset clears everything")
    func eligibleIsPureAndResetClears() {
        let policy = policy(launches: 2, cooking: 1)
        let now = date(days: 1)
        #expect(policy.isEligible(for: .finishedCooking, appVersion: "2.7.0", now: now, calendar: calendar))
        #expect(policy.isEligible(for: .finishedCooking, appVersion: "2.7.0", now: now, calendar: calendar))
        #expect(policy.lastRequestedVersion == nil)
        #expect(policy.lastRequestedAt == nil)
        #expect(!policy.isEligible(for: .finishedCooking, appVersion: "", now: now, calendar: calendar))
        #expect(policy.consumeReviewRequest(for: .finishedCooking, appVersion: "2.7.0", now: now, calendar: calendar))
        policy.reset()
        #expect(policy.launchCount == 0)
        #expect(policy.usageDayCount == 0)
        #expect(policy.successfulImportCount == 0)
        #expect(policy.completedCookingCount == 0)
        #expect(policy.completedSessions == 0)
        #expect(policy.lastRequestedVersion == nil)
        #expect(policy.lastRequestedAt == nil)
        #expect(policy.lastErrorAt == nil)
    }
}

