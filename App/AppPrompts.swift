import Foundation

/// When the app offers Pro on its own and asks for a rating. Each moment comes
/// once per install; the flags live in the app's own defaults.
enum AppPrompts {
    private static let defaults = UserDefaults.standard
    private static let installedKey = "installedAt"
    private static let paywallPendingKey = "paywallAfterOnboardingPending"
    private static let paywallOnboardingKey = "paywallAfterOnboardingShown"
    private static let paywallUsageKey = "paywallAfterUsageShown"
    private static let reviewTryKey = "reviewAfterTryShown"
    private static let reviewPurchaseKey = "reviewAfterPurchaseShown"
    private static let reviewAskedAtKey = "reviewAskedAt"
    private static let reviewLikedVersionKey = "reviewLikedVersion"

    /// Use that shows the keyboard has become a habit.
    static let paywallWords = 100, paywallDays = 3
    /// Words written or days used before the keyboard asks how it is going.
    static let reviewWords = 50, reviewDays = 3
    /// Days between two "How is Nihongo?" questions; a purchase may ask sooner.
    static let reviewGapDays = 120, reviewGapAfterPurchaseDays = 14

    /// Set at the first launch of a version that has this (for people updating,
    /// that launch stands in for the install).
    static func noteLaunch(now: Date = Date()) {
        if defaults.object(forKey: installedKey) == nil { defaults.set(now, forKey: installedKey) }
    }

    static var daysSinceInstall: Int {
        guard let installed = defaults.object(forKey: installedKey) as? Date else { return 0 }
        return Int(Date().timeIntervalSince(installed) / 86_400)
    }

    /// Onboarding finished: Pro is offered when the main screen first appears.
    static func onboardingFinished() {
        guard !defaults.bool(forKey: paywallOnboardingKey) else { return }
        defaults.set(true, forKey: paywallPendingKey)
    }

    /// Pro was offered in this launch: no rating request then.
    private(set) static var paywallShownThisLaunch = false

    /// Whether to show Pro now, and marks it shown. `isPro` people never see it.
    static func takePaywall(isPro: Bool) -> Bool {
        guard !paywallShownThisLaunch else { return false }
        if defaults.bool(forKey: paywallPendingKey) {
            defaults.set(false, forKey: paywallPendingKey)
            guard !isPro, !defaults.bool(forKey: paywallOnboardingKey) else { return false }
            defaults.set(true, forKey: paywallOnboardingKey)
            paywallShownThisLaunch = true
            return true
        }
        guard !isPro, !defaults.bool(forKey: paywallUsageKey),
              KeyboardUsage.words >= paywallWords || KeyboardUsage.days >= paywallDays else { return false }
        defaults.set(true, forKey: paywallUsageKey)
        paywallShownThisLaunch = true
        return true
    }

    /// Whether to ask "How is Nihongo?" now, and marks it asked. Nobody is asked
    /// twice within `reviewGapDays` (`reviewGapAfterPurchaseDays` for a purchase),
    /// nor again in a version they already said they like.
    static func takeReview(_ moment: ReviewMoment, now: Date = Date()) -> Bool {
        guard !paywallShownThisLaunch || moment == .purchase else { return false }
        if let liked = defaults.string(forKey: reviewLikedVersionKey), liked == appVersion { return false }
        if let asked = defaults.object(forKey: reviewAskedAtKey) as? Date {
            let gap = moment == .purchase ? reviewGapAfterPurchaseDays : reviewGapDays
            guard now.timeIntervalSince(asked) >= Double(gap) * 86_400 else { return false }
        }
        switch moment {
        case .tryIt:
            guard take(reviewTryKey) else { return false }
        case .purchase:
            guard take(reviewPurchaseKey) else { return false }
        case .usage:
            guard KeyboardUsage.words >= reviewWords || KeyboardUsage.days >= reviewDays else { return false }
        }
        defaults.set(now, forKey: reviewAskedAtKey)
        return true
    }

    /// 👍: the App Store's own rating request follows, and this version is done.
    static func noteLiked() { defaults.set(appVersion, forKey: reviewLikedVersionKey) }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private static func take(_ key: String) -> Bool {
        guard !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        return true
    }
}

/// The moments that may ask "How is Nihongo?".
enum ReviewMoment {
    /// The first Japanese written in onboarding's try-it box.
    case tryIt
    /// The keyboard is in real use: `reviewWords` words or `reviewDays` days.
    case usage
    /// Pro was just bought.
    case purchase
}
