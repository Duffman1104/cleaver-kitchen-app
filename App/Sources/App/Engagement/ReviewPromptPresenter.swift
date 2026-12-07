import Core
import StoreKit
import SwiftUI

/// Signals a positive moment the review prompt may follow. Posted from
/// Cooking Mode and import saves; `RootView` is the only listener so the
/// StoreKit request always happens after the originating screen has left
/// (and never mid-cook).
enum ReviewPromptSignal {
    static let finishedCooking = Notification.Name("com.bradwikholm.cleaver.reviewPrompt.finishedCooking")
    static let successfulImport = Notification.Name("com.bradwikholm.cleaver.reviewPrompt.successfulImport")
    static let sessionStartedAtKey = "sessionStartedAt"
    static let sessionHadErrorKey = "sessionHadError"

    static func postFinishedCooking(sessionStartedAt: Date? = nil, sessionHadError: Bool = false) {
        var info: [AnyHashable: Any] = [sessionHadErrorKey: sessionHadError]
        if let sessionStartedAt { info[sessionStartedAtKey] = sessionStartedAt }
        NotificationCenter.default.post(name: finishedCooking, object: nil, userInfo: info)
    }

    static func postSuccessfulImport() {
        NotificationCenter.default.post(name: successfulImport, object: nil)
    }
}

/// Asks for an App Store review through SwiftUI's `requestReview` only,
/// after a short delay, and never while a Timer Done card is up.
@MainActor
enum ReviewPromptPresenter {
    static let delay: Duration = .milliseconds(700)
    static let timerDoneTimeout: TimeInterval = 90

    /// UI tests pass `-UITest…` (or `-UITests`). The real StoreKit prompt
    /// is suppressed so it cannot cover controls. `-UITestStubReviewPrompt`
    /// increments a hidden counter instead, for the review-gate suite.
    static var isUITestRun: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-UITests") || args.contains(where: { $0.hasPrefix("-UITest") })
    }

    static var shouldStub: Bool {
        ProcessInfo.processInfo.arguments.contains("-UITestStubReviewPrompt")
    }

    static func consider(
        _ event: ReviewPromptPolicy.Event,
        policy: ReviewPromptPolicy = ReviewPromptPolicy(),
        timerStore: TimerStore,
        requestReview: RequestReviewAction,
        appVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
        sessionStartedAt: Date? = nil,
        sessionHadError: Bool = false,
        stub: (() -> Void)? = nil
    ) {
        guard policy.isEligible(
            for: event,
            appVersion: appVersion,
            sessionStartedAt: sessionStartedAt,
            sessionHadError: sessionHadError
        ) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            let deadline = Date().addingTimeInterval(timerDoneTimeout)
            while !timerStore.finishedTimers.isEmpty, Date() < deadline {
                try? await Task.sleep(for: .milliseconds(250))
            }
            // Still ringing: skip this chance and leave the version unused.
            guard timerStore.finishedTimers.isEmpty else { return }
            guard policy.consumeReviewRequest(
                for: event,
                appVersion: appVersion,
                sessionStartedAt: sessionStartedAt,
                sessionHadError: sessionHadError
            ) else { return }
            if shouldStub {
                if let stub {
                    stub()
                } else {
                    incrementStubCount()
                }
                return
            }
            guard !isUITestRun else { return }
            requestReview()
        }
    }

    static func incrementStubCount() {
        let key = "UITestReviewRequestCount"
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: key) + 1, forKey: key)
    }
}
