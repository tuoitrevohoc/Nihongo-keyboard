import Foundation

/// What shows under each candidate on the bar.
enum CandidateHint: String, CaseIterable, Identifiable {
    case off, meaning, reading

    var id: String { rawValue }
}

/// How readings are written under candidates and in lookups: in kana (たべる)
/// or in romaji (taberu), for those still learning kana.
enum ReadingStyle: String, CaseIterable, Identifiable {
    case kana, romaji

    var id: String { rawValue }

    /// A kana reading, written in this style.
    func show(_ kana: String) -> String {
        switch self {
        case .kana: return kana
        case .romaji: return Romaji.romaji(kana)
        }
    }
}

/// How Japanese is typed: romaji on QWERTY, or kana on the 12-key flick pad
/// (tap for the key's kana, flick left, up, right or down for the others).
enum KanaLayout: String, CaseIterable, Identifiable {
    case romaji, flick

    var id: String { rawValue }
}

/// The keyboard's own options, set on the app's "Customize the keyboard" screen.
/// Like the meaning language, they go through the app group and the shared
/// keychain: the keyboard reads them each time it comes up (`reloadSettings`).
enum KeyboardSettings {
    private static let translateKey = "translateSentence"
    private static let hintKey = "candidateHint"
    private static let doubleSpaceKey = "doubleSpacePeriod"

    /// The meaning line translates the whole sentence (Nihongo Pro, and only where
    /// Apple Translation runs in a keyboard). On unless turned off.
    static var translatesSentence: Bool {
        get { flag(translateKey) ?? true }
        set { store(newValue ? "1" : "0", translateKey) }
    }

    /// A short meaning under each candidate (Nihongo Pro; the reading without it)
    /// unless the person picks the reading or nothing. The choice is kept, so the
    /// meanings come back when Pro does.
    static var candidateHint: CandidateHint {
        get {
            let hint = read(hintKey).flatMap(CandidateHint.init(rawValue:)) ?? .meaning
            return hint == .meaning && !NihongoPro.isActive ? .reading : hint
        }
        set { store(newValue.rawValue, hintKey) }
    }

    /// Two quick spaces end the sentence, as on Apple's keyboards. On unless turned off.
    static var doubleSpacePeriod: Bool {
        get { flag(doubleSpaceKey) ?? true }
        set { store(newValue ? "1" : "0", doubleSpaceKey) }
    }

    /// A light tap on each key. iOS only lets a keyboard with Full Access play it. On unless turned off.
    static var keyHaptics: Bool {
        get { flag("keyHaptics") ?? true }
        set { store(newValue ? "1" : "0", "keyHaptics") }
    }

    /// Japanese marks (、。？「」) while typing Japanese; off gives Western ones (, . ?).
    static var japanesePunctuation: Bool {
        get { flag("japanesePunctuation") ?? true }
        set { store(newValue ? "1" : "0", "japanesePunctuation") }
    }

    /// Readings in kana unless the person picks romaji.
    static var readingStyle: ReadingStyle {
        get { read("readingStyle").flatMap(ReadingStyle.init(rawValue:)) ?? .kana }
        set { store(newValue.rawValue, "readingStyle") }
    }

    /// Romaji on QWERTY unless the person picks the flick pad.
    static var kanaLayout: KanaLayout {
        get { read("kanaLayout").flatMap(KanaLayout.init(rawValue:)) ?? .romaji }
        set { store(newValue.rawValue, "kanaLayout") }
    }

    /// Whether this iPhone can translate inside a keyboard: Apple Translation
    /// sessions outside SwiftUI need iOS 26.
    static var deviceTranslates: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    private static func flag(_ key: String) -> Bool? { read(key).map { $0 == "1" } }

    private static func read(_ key: String) -> String? {
        GlossLanguage.defaults.string(forKey: key) ?? SharedKeychain.string(key)
    }

    private static func store(_ value: String, _ key: String) {
        GlossLanguage.defaults.set(value, forKey: key)
        SharedKeychain.set(value, for: key)
    }
}
