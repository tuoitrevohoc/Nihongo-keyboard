import Foundation

/// Whether Nihongo Pro is on, for the app and the keyboard. Only the app can ask
/// StoreKit reliably, so it writes the date Pro runs until to the shared keychain
/// and the keyboard reads that. The paid features check this at their own entry
/// points (SentenceTranslator, NaturalPhrasing), so the keyboard's views simply
/// fall back to word meanings.
enum NihongoPro {
    private static let untilKey = "proUntil"
    private static let debugFreeKey = "debugFreeTier"
    private static let lock = NSLock()
    private static var cached: (until: Double, read: Date)?
    /// The keyboard asks on every key; the keychain is not that cheap.
    private static let cacheLife: TimeInterval = 10

    private static var until: Double {
        lock.lock()
        defer { lock.unlock() }
        if let cached, Date().timeIntervalSince(cached.read) < cacheLife { return cached.until }
        let value = SharedKeychain.string(untilKey).flatMap(Double.init) ?? 0
        cached = (value, Date())
        return value
    }

    static var isActive: Bool {
        #if DEBUG
        // Development builds follow Settings' "Test Nihongo Pro" switch alone, so
        // the free tier can be tried even on a device that bought Pro.
        return !debugFreeTier
        #else
        return purchaseIsActive
        #endif
    }

    /// What the App Store purchase alone says, whatever a Debug switch says.
    static var purchaseIsActive: Bool { until > Date().timeIntervalSince1970 }

    /// It was on and ran out: renewed or not, only opening the app can tell.
    static var hasLapsed: Bool { !isActive && until > 0 }

    /// Called by the app after asking StoreKit. nil: no purchase.
    static func publish(until date: Date?) {
        SharedKeychain.set(date.map { String($0.timeIntervalSince1970) } ?? "", for: untilKey)
        lock.lock()
        cached = nil
        lock.unlock()
    }

    #if DEBUG
    static var debugFreeTier: Bool {
        get { SharedKeychain.string(debugFreeKey) == "1" }
        set { SharedKeychain.set(newValue ? "1" : "0", for: debugFreeKey) }
    }
    #endif

    /// What the keyboard says where a paid feature would be.
    static func lockedMessage(_ language: GlossLanguage) -> String {
        if hasLapsed {
            return language.text("Mở app Nihongo để cập nhật Nihongo Pro.", "Open the Nihongo app to update Nihongo Pro.")
        }
        return language.text("Đây là tính năng của Nihongo Pro. Nâng cấp trong app Nihongo.", "This is a Nihongo Pro feature. Upgrade in the Nihongo app.")
    }
}
