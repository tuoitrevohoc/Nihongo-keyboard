import Foundation

/// How much the keyboard has been used: Japanese words written and the days it was
/// used on. Counts only, never text. The keyboard writes them to the App Group;
/// the app reads them to decide when to show Pro or ask for a rating.
enum KeyboardUsage {
    private static let wordsKey = "usageWords"
    private static let daysKey = "usageDays"
    private static let lastDayKey = "usageLastDay"

    private static var defaults: UserDefaults { GlossLanguage.defaults }

    /// Japanese words written so far.
    static var words: Int { defaults.integer(forKey: wordsKey) }

    /// Distinct days the keyboard wrote Japanese on.
    static var days: Int { defaults.integer(forKey: daysKey) }

    /// Counts what the keyboard just wrote. A Japanese word is about two
    /// characters, so a pick counts as half its characters, at least one.
    static func record(_ text: String, now: Date = Date()) {
        let han = text.filter(\.isJapanese).count
        guard han > 0 else { return }
        defaults.set(words + max(1, (han + 1) / 2), forKey: wordsKey)
        let day = Int((now.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: now))) / 86_400)
        if defaults.object(forKey: lastDayKey) == nil || defaults.integer(forKey: lastDayKey) != day {
            defaults.set(day, forKey: lastDayKey)
            defaults.set(days + 1, forKey: daysKey)
        }
    }
}
