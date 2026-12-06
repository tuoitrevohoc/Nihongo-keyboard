import Foundation
import NaturalLanguage
#if canImport(Translation)
import Translation
#endif

/// Translates with Apple's on-device Translation (iOS 26: a session can be made
/// outside SwiftUI once the languages are installed), both ways:
/// - Japanese to the meaning language: the sentence being typed, on the meaning line;
/// - the user's language to Japanese: the keyboard's Translate tile, which turns
///   the line written with another keyboard into Japanese.
/// Meaning-line requests are debounced, and only the newest result is delivered.
@MainActor
final class SentenceTranslator {
    static let shared = SentenceTranslator()

    /// One direction between Japanese and a meaning language.
    struct Pair: Hashable {
        var language: GlossLanguage
        var toJapanese: Bool

        /// The meaning language's code for Japanese → meaning; with ">ja" the other way.
        var key: String { toJapanese ? language.rawValue + ">ja" : language.rawValue }
        var source: Locale.Language { toJapanese ? SentenceTranslator.target(language) : SentenceTranslator.source }
        var target: Locale.Language { toJapanese ? SentenceTranslator.source : SentenceTranslator.target(language) }

        /// Translation can hand the text back unchanged: that is no translation.
        func accepts(_ text: String) -> Bool {
            toJapanese ? SentenceTranslator.isJapanese(text) : language.accepts(text)
        }
    }

    private var cache: [String: String] = [:]
    private var pending: [Bool: Task<Void, Never>] = [:]
    private var sessions: [String: AnyObject] = [:]
    /// After a failure, the keyboard falls back to word meanings and tries
    /// again after a short pause (the languages may have been downloaded since).
    private var failedUntil: [String: Date] = [:]
    /// Why the last translation failed, for each direction (key: toJapanese).
    private var errors: [Bool: String] = [:]
    /// Why the last Japanese → meaning language translation failed, shown on the meaning line.
    var lastError: String? { errors[false] }
    /// Why the last translation into Japanese failed, shown on the translate card.
    var lastJapaneseError: String? { errors[true] }
    /// False in a keyboard the user has not given Full Access: there
    /// Translation fails even though the languages are installed.
    /// Also tells the app, which has no other way to find out.
    var hasFullAccess = true {
        didSet { SharedKeychain.set(hasFullAccess ? "1" : "0", for: "keyboardFullAccess") }
    }

    nonisolated static let source = Locale.Language(identifier: "ja")

    nonisolated static func target(_ language: GlossLanguage) -> Locale.Language {
        Locale.Language(identifier: language.rawValue)
    }

    /// Mostly Japanese script: what a Japanese translation looks like.
    nonisolated static func isJapanese(_ text: String) -> Bool {
        var japanese = 0, other = 0
        for character in text where character.isLetter {
            if character.isJapanese { japanese += 1 } else { other += 1 }
        }
        return japanese > 0 && other <= japanese
    }

    /// Whether a line was written with another keyboard, so it can be turned
    /// into Japanese: it has letters and no kana. Chinese has no kana, so a
    /// line of hanzi alone counts as written elsewhere too.
    nonisolated static func isWrittenElsewhere(_ text: String) -> Bool {
        var letters = false, kana = false
        for character in text where character.isLetter {
            letters = true
            if character.isHiragana || character.isKatakana { kana = true }
        }
        return letters && !kana
    }

    /// The language of text written with another keyboard, among Nihongo's.
    nonisolated static func language(of text: String) -> GlossLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = GlossLanguage.allCases.map { NLLanguage(String($0.rawValue.prefix(2))) }
        recognizer.processString(text)
        return recognizer.dominantLanguage.flatMap { GlossLanguage(locale: $0.rawValue) }
    }

    // MARK: Japanese → meaning language

    func cached(_ text: String, _ language: GlossLanguage) -> String? {
        cached(text, Pair(language: language, toJapanese: false))
    }

    func isUnavailable(_ language: GlossLanguage) -> Bool {
        isUnavailable(Pair(language: language, toJapanese: false))
    }

    /// Calls `completion` with the translation, or nil when it is not possible.
    func translate(_ text: String, to language: GlossLanguage, delay: Double = 0.2,
                   completion: @escaping (String?) -> Void) {
        translate(text, Pair(language: language, toJapanese: false), delay: delay, completion: completion)
    }

    /// One translation, not debounced and not cancelled by the next request:
    /// for the candidate list. Shares the cache with the meaning line.
    func translateNow(_ text: String, to language: GlossLanguage) async -> String? {
        await translateNow(text, Pair(language: language, toJapanese: false))
    }

    // MARK: Meaning language → Japanese

    func cachedJapanese(_ text: String, from language: GlossLanguage) -> String? {
        cached(text, Pair(language: language, toJapanese: true))
    }

    /// The Japanese for `text`, written in `language`; not debounced.
    func japaneseNow(_ text: String, from language: GlossLanguage) async -> String? {
        await translateNow(text, Pair(language: language, toJapanese: true))
    }

    // MARK: Both directions

    private func cached(_ text: String, _ pair: Pair) -> String? {
        NihongoPro.isActive ? cache[pair.key + "|" + text] : nil
    }

    private func isUnavailable(_ pair: Pair) -> Bool {
        (failedUntil[pair.key] ?? .distantPast) > Date()
    }

    private func translate(_ text: String, _ pair: Pair, delay: Double, completion: @escaping (String?) -> Void) {
        pending[pair.toJapanese]?.cancel()
        guard NihongoPro.isActive else {
            errors[pair.toJapanese] = NihongoPro.hasLapsed || pair.toJapanese ? NihongoPro.lockedMessage(pair.language) : nil
            completion(nil)
            return
        }
        let key = pair.key + "|" + text
        if let hit = cache[key] { completion(hit); return }
        guard !isUnavailable(pair) else { completion(nil); return }
        pending[pair.toJapanese] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            let result = await self.run(text, pair)
            guard !Task.isCancelled else { return }
            if let result { self.remember(result, for: key) }
            completion(result)
        }
    }

    private func translateNow(_ text: String, _ pair: Pair) async -> String? {
        guard NihongoPro.isActive else {
            if pair.toJapanese { errors[pair.toJapanese] = NihongoPro.lockedMessage(pair.language) }
            return nil
        }
        guard !isUnavailable(pair) else { return nil }
        let key = pair.key + "|" + text
        if let hit = cache[key] { return hit }
        guard let result = await run(text, pair) else { return nil }
        remember(result, for: key)
        return result
    }

    private func remember(_ result: String, for key: String) {
        if cache.count > 300 { cache.removeAll() }
        cache[key] = result
    }

    private func run(_ text: String, _ pair: Pair) async -> String? {
        let lang = pair.language
        #if canImport(Translation)
        if #available(iOS 26.0, *) {
            let session: TranslationSession
            if let existing = sessions[pair.key] as? TranslationSession {
                session = existing
            } else {
                session = TranslationSession(installedSource: pair.source, target: pair.target)
                sessions[pair.key] = session
            }
            do {
                let translated = try await session.translate(text).targetText
                errors[pair.toJapanese] = nil
                // It can hand the text back unchanged; the word's meaning is better.
                return pair.accepts(translated) ? translated : nil
            } catch {
                // Each key press cancels the request before it: that says
                // nothing about whether translation works.
                if Task.isCancelled { return nil }
                failedUntil[pair.key] = Date().addingTimeInterval(8)
                sessions[pair.key] = nil
                let status = await Self.status(pair)
                let name = lang.name
                switch (status, pair.toJapanese) {
                case ("supported", false):
                    errors[pair.toJapanese] = lang.text("chưa tải 日本語→%1$@ trong app Nihongo", "download 日本語→%1$@ in the Nihongo app", name)
                case ("supported", true):
                    errors[pair.toJapanese] = lang.text("chưa tải %1$@→日本語 trong app Nihongo", "download %1$@→日本語 in the Nihongo app", name)
                case ("unsupported", false):
                    errors[pair.toJapanese] = lang.text("iOS không dịch được 日本語→%1$@", "iOS can't translate 日本語→%1$@", name)
                case ("unsupported", true):
                    errors[pair.toJapanese] = lang.text("iOS không dịch được %1$@→日本語", "iOS can't translate %1$@→日本語", name)
                case ("installed", _) where !hasFullAccess:
                    errors[pair.toJapanese] = lang.text("cần bật Cho phép truy cập đầy đủ cho bàn phím Nihongo", "turn on Allow Full Access for the Nihongo keyboard")
                default:
                    errors[pair.toJapanese] = lang.text("chưa dịch được câu này, thử lại sau", "couldn't translate this sentence; try again later")
                }
                return nil
            }
        }
        errors[pair.toJapanese] = lang.text("cần iOS 26 để dịch câu", "sentence translation needs iOS 26")
        #else
        errors[pair.toJapanese] = lang.text("máy này không dịch được câu", "translation isn't available here")
        #endif
        return nil
    }

    /// Whether one direction's languages are downloaded.
    static func status(_ pair: Pair) async -> String {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            let status = await LanguageAvailability().status(from: pair.source, to: pair.target)
            switch status {
            case .installed: return "installed"
            case .supported: return "supported"
            case .unsupported: return "unsupported"
            @unknown default: return "unsupported"
            }
        }
        #endif
        return "unsupported"
    }

    /// Whether the language pair is downloaded both ways, for the app's settings:
    /// "supported" while either direction still needs a download.
    static func status(_ language: GlossLanguage) async -> String {
        let from = await status(Pair(language: language, toJapanese: false))
        let to = await status(Pair(language: language, toJapanese: true))
        if from == "supported" || to == "supported" { return "supported" }
        if from == "installed" || to == "installed" { return "installed" }
        return "unsupported"
    }
}
