import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// A "more natural" rewrite of a Japanese sentence from Apple's on-device
/// language model (iOS 26+, Apple Intelligence on). The model runs in a
/// system process, so it does not count against the keyboard's memory.
enum NaturalPhrasing {
    struct Suggestion {
        var sentence: String
        /// What changed, worked out from the two sentences (see `changes`).
        var note: String
        /// The sentence it rewrites.
        var original: String

        /// Whether the model left the sentence as it was, but for punctuation
        /// and spaces: then there is nothing to suggest.
        var isUnchanged: Bool { NaturalPhrasing.sameWords(sentence, original) }
    }

    enum Failure: Error {
        case unavailable(String)
        case failed(String)
    }

    /// Whether to offer the feature at all on this device.
    static var isAvailable: Bool {
        guard NihongoPro.isActive else { return false }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Whether Apple Intelligence can run on this device right now, Pro or not.
    /// Features that only exist through the model hide themselves without it.
    static var hasAppleIntelligence: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Why it is not available, in the meaning language; nil when it is.
    static func unavailableReason(_ language: GlossLanguage) -> String? {
        guard NihongoPro.isActive else { return NihongoPro.lockedMessage(language) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.appleIntelligenceNotEnabled):
                return language.text("Bật Apple Intelligence trong Cài đặt để dùng gợi ý cách nói tự nhiên.", "Turn on Apple Intelligence in Settings for natural phrasing.")
            case .unavailable(.modelNotReady):
                return language.text("Mô hình của Apple đang tải về, thử lại sau.", "Apple's model is still downloading; try again later.")
            default:
                return language.text("Máy này không hỗ trợ Apple Intelligence.", "This device does not support Apple Intelligence.")
            }
        }
        #endif
        return language.text("Cần iOS 26 trở lên.", "Requires iOS 26 or later.")
    }

    /// `split` cuts a sentence into words for the note on what changed (see `changes`).
    static func suggest(for sentence: String, language: GlossLanguage,
                        split: @escaping (String) -> [String] = { $0.map(String.init) }) async -> Result<Suggestion?, Failure> {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard NihongoPro.isActive, case .available = SystemLanguageModel.default.availability else {
                return .failure(.unavailable(unavailableReason(language) ?? ""))
            }
            let session = LanguageModelSession(instructions: """
                You are a native Japanese teacher helping a learner. Given a sentence the learner wrote \
                in Japanese, give the one way a native speaker would most naturally say the same thing \
                in Japanese. Keep the learner's meaning and politeness level (です/ます or plain form); fix \
                grammar, particles, word choice and collocations. Write words in kanji where a native \
                speaker would. If the sentence is already natural, return it unchanged.
                """)
            do {
                let rewrite = try await session.respond(to: sentence, generating: Rewrite.self).content
                let natural = rewrite.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !natural.isEmpty else { return .success(nil) }
                // The model's own note was often wrong ("Added 今日" for a 今日
                // it only moved), so the note says what the diff shows.
                return .success(Suggestion(sentence: natural, note: changes(from: sentence, to: natural, language: language, split: split) ?? "",
                                           original: sentence))
            } catch {
                return .failure(.failed(error.localizedDescription))
            }
        }
        #endif
        return .failure(.unavailable(unavailableReason(language) ?? ""))
    }
}

extension NaturalPhrasing {
    /// The words of a sentence without its punctuation and spaces.
    static func words(_ sentence: String) -> [Character] {
        sentence.filter { !$0.isWhitespace && !$0.isPunctuation && !$0.isSymbol }.map { $0 }
    }

    static func sameWords(_ a: String, _ b: String) -> Bool { words(a) == words(b) }

    /// What a rewrite changed, in the meaning language: "Moved 今日",
    /// "を → が", "Added とても", "Removed の". `split` cuts a sentence into words
    /// (`NihongoDictionary.words(in:)`) so a change reads as whole words
    /// (勉強 → 学習); without it each character is a word. Nil when the words
    /// are the same, and when so much changed that a list would not help.
    static func changes(from original: String, to rewrite: String, language: GlossLanguage,
                        split: (String) -> [String] = { $0.map(String.init) }) -> String? {
        guard !sameWords(original, rewrite) else { return nil }
        func tokens(_ text: String) -> [String] {
            let plain = String(words(text))
            let cut = split(plain)
            return cut.joined() == plain ? cut : plain.map(String.init)
        }
        let a = tokens(original), b = tokens(rewrite)
        // Longest common subsequence, then the runs outside it on either side.
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        struct Edit { var removed: [String] = []; var added: [String] = [] }
        var edits: [Edit] = [], current = Edit(), i = 0, j = 0
        func close() { if !current.removed.isEmpty || !current.added.isEmpty { edits.append(current); current = Edit() } }
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] {
                close(); i += 1; j += 1
            } else if j < b.count, i == a.count || table[i][j + 1] >= table[i + 1][j] {
                current.added.append(b[j]); j += 1
            } else {
                current.removed.append(a[i]); i += 1
            }
        }
        close()
        // Words taken out in one place and put back in another were moved,
        // even when more was added with them (毎日 → 毎日も).
        var moved: [String] = []
        for index in edits.indices where !edits[index].removed.isEmpty && edits[index].added.isEmpty {
            let run = edits[index].removed
            for other in edits.indices where other != index && edits[other].removed.isEmpty {
                let added = edits[other].added
                guard added.count >= run.count,
                      let start = (0...(added.count - run.count)).first(where: { Array(added[$0..<($0 + run.count)]) == run }) else { continue }
                moved.append(run.joined())
                edits[index].removed = []
                edits[other].added.removeSubrange(start..<(start + run.count))
                break
            }
        }
        var parts = moved.map { language.text("Đổi vị trí %1$@", "Moved %1$@", $0) }
        for edit in edits {
            let removed = edit.removed.joined(), added = edit.added.joined()
            switch (removed.isEmpty, added.isEmpty) {
            case (false, false): parts.append("\(removed) → \(added)")
            case (true, false): parts.append(language.text("Thêm %1$@", "Added %1$@", added))
            case (false, true): parts.append(language.text("Bỏ %1$@", "Removed %1$@", removed))
            case (true, true): break
            }
        }
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        return parts.joined(separator: "; ")
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct Rewrite {
    @Guide(description: "The single most natural way to say the sentence, in Japanese")
    var sentence: String
}
#endif
