import Foundation

/// When Cleaver may ask for an App Store rating via SwiftUI's `requestReview`.
///
/// The app calls `requestReview` only when `consumeReviewRequest` returns true
/// after a positive moment:
/// - finishing a recipe in Cooking Mode (Done on the last step, not leaving
///   early), or finishing a Cook Together plan (not stopping early)
/// - or the 3rd successful recipe import (URL, X, share-extension hand-off,
///   photo/text parse). Backup restores do not count.
///
/// Common gates, on top of that event:
/// - never on the first launch or first session (`minimumLaunches`)
/// - at least `minimumUsageDays` distinct calendar days of use
/// - at most once per app version (`CFBundleShortVersionString`)
/// - at least `minimumDaysBetweenRequests` days since the last ask
///
/// Cooking-session errors still suppress a prompt for that finish (same as
/// 2.3.1). The App layer also waits until Cooking Mode has dismissed and no
/// Timer Done card is on screen before calling StoreKit.
///
/// Counters live in plain (non-synced) `UserDefaults`; they're per device on
/// purpose, so a new iPad doesn't inherit the iPhone's "already asked".
public struct ReviewPromptPolicy {
    /// Launches before a prompt is allowed. 2 = never on the first session.
    public static let minimumLaunches = 2
    /// Distinct calendar days the app has been opened.
    public static let minimumUsageDays = 2
    /// The import trigger fires after this many successful (non-backup) saves.
    public static let minimumSuccessfulImports = 3
    /// Cooldown between StoreKit asks, matching Apple's roughly 3-per-year cap.
    public static let minimumDaysBetweenRequests = 120

    public enum Event: Equatable, Sendable {
        case finishedCooking
        case successfulImport
    }

    enum Key {
        static let launchCount = "engagement.launchCount"
        static let usageDays = "engagement.usageDayStamps"
        static let successfulImports = "engagement.successfulImportCount"
        static let completedCooking = "engagement.completedCookingSessions"
        /// 2.3.1 key, still updated so existing UI-test seeds keep working.
        static let completedSessions = "engagement.completedCookTogetherSessions"
        static let lastRequestedVersion = "engagement.reviewRequestedForVersion"
        static let lastRequestedAt = "engagement.reviewRequestedAt"
        static let lastErrorAt = "engagement.lastErrorAt"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var launchCount: Int { defaults.integer(forKey: Key.launchCount) }
    public var usageDayStamps: [String] { defaults.stringArray(forKey: Key.usageDays) ?? [] }
    public var usageDayCount: Int { usageDayStamps.count }
    public var successfulImportCount: Int { defaults.integer(forKey: Key.successfulImports) }
    public var completedCookingCount: Int { defaults.integer(forKey: Key.completedCooking) }
    public var completedSessions: Int { defaults.integer(forKey: Key.completedSessions) }
    public var lastRequestedVersion: String? { defaults.string(forKey: Key.lastRequestedVersion) }
    public var lastRequestedAt: Date? { defaults.object(forKey: Key.lastRequestedAt) as? Date }
    public var lastErrorAt: Date? { defaults.object(forKey: Key.lastErrorAt) as? Date }

    /// Call once per process launch.
    public func recordLaunch(at date: Date = Date(), calendar: Calendar = .current) {
        defaults.set(launchCount + 1, forKey: Key.launchCount)
        recordUsageDay(at: date, calendar: calendar)
        // Older builds recorded a version but not a date. Start the 120-day
        // clock from this launch so we don't immediately re-ask.
        if lastRequestedVersion != nil, lastRequestedAt == nil {
            defaults.set(date, forKey: Key.lastRequestedAt)
        }
    }

    public func recordUsageDay(at date: Date = Date(), calendar: Calendar = .current) {
        let stamp = Self.dayStamp(date, calendar: calendar)
        var days = usageDayStamps
        guard !days.contains(stamp) else { return }
        days.append(stamp)
        defaults.set(days, forKey: Key.usageDays)
    }

    /// Something visibly failed (a save, a sample menu, a notification…).
    public func recordError(at date: Date = Date()) {
        defaults.set(date, forKey: Key.lastErrorAt)
    }

    /// A recipe the user imported (not a backup restore, not a sample seed).
    @discardableResult
    public func recordSuccessfulImport() -> Int {
        let total = successfulImportCount + 1
        defaults.set(total, forKey: Key.successfulImports)
        return total
    }

    /// Call when the user finishes Cooking Mode on the last step, or
    /// finishes a Cook Together plan (not an early exit).
    @discardableResult
    public func recordFinishedCooking() -> Int {
        let total = completedCookingCount + 1
        defaults.set(total, forKey: Key.completedCooking)
        return total
    }

    /// 2.3.1 entry point: a finished Cook Together plan. Any finished plan
    /// now counts as finished cooking; the legacy 2+ dish counter is still
    /// incremented for plans of 2 or more dishes.
    @discardableResult
    public func recordFinishedSession(dishCount: Int) -> Int {
        _ = recordFinishedCooking()
        guard dishCount >= 2 else { return completedSessions }
        let total = completedSessions + 1
        defaults.set(total, forKey: Key.completedSessions)
        return total
    }

    /// Pure check, no side effects.
    public func isEligible(
        for event: Event,
        appVersion: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        sessionStartedAt: Date? = nil,
        sessionHadError: Bool = false
    ) -> Bool {
        guard !appVersion.isEmpty else { return false }
        guard launchCount >= Self.minimumLaunches else { return false }
        guard usageDayCount >= Self.minimumUsageDays else { return false }
        guard lastRequestedVersion != appVersion else { return false }
        guard hasSatisfiedCooldown(now: now, calendar: calendar) else { return false }
        switch event {
        case .finishedCooking:
            if sessionHadError { return false }
            if let sessionStartedAt, let lastErrorAt, lastErrorAt >= sessionStartedAt { return false }
        case .successfulImport:
            guard successfulImportCount >= Self.minimumSuccessfulImports else { return false }
        }
        return true
    }

    /// True means "call `requestReview` now"; the version and date are then
    /// marked so the prompt is not asked again until a later version and
    /// the cooldown have both elapsed.
    @discardableResult
    public func consumeReviewRequest(
        for event: Event,
        appVersion: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        sessionStartedAt: Date? = nil,
        sessionHadError: Bool = false
    ) -> Bool {
        guard isEligible(
            for: event,
            appVersion: appVersion,
            now: now,
            calendar: calendar,
            sessionStartedAt: sessionStartedAt,
            sessionHadError: sessionHadError
        ) else { return false }
        defaults.set(appVersion, forKey: Key.lastRequestedVersion)
        defaults.set(now, forKey: Key.lastRequestedAt)
        return true
    }

    /// Clears every counter (Debug / UI tests).
    public func reset() {
        let keys = [
            Key.launchCount, Key.usageDays, Key.successfulImports,
            Key.completedCooking, Key.completedSessions,
            Key.lastRequestedVersion, Key.lastRequestedAt, Key.lastErrorAt
        ]
        for key in keys { defaults.removeObject(forKey: key) }
    }

    public static func dayStamp(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private func hasSatisfiedCooldown(now: Date, calendar: Calendar) -> Bool {
        guard let lastRequestedAt else {
            // A version with no date is treated as "asked just now" only if
            // `recordLaunch` has not yet backfilled; still block to be safe.
            return lastRequestedVersion == nil
        }
        let from = calendar.startOfDay(for: lastRequestedAt)
        let to = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        return days >= Self.minimumDaysBetweenRequests
    }
}

