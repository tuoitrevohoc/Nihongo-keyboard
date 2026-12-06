import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// A second opinion on a sentence from Apple's on-device model, for mistakes
/// the rules in grammar.json do not list, kept to basic mistakes. It still flags
/// some correct sentences, so its findings are suggestions: labelled as such
/// and left out of the rules' count. Anything short of a usable answer
/// (no model, a refusal, an error) is nil, and the keyboard shows rules only.
/// Sentences stay in memory here, never in a log.
enum GrammarCheck {
    struct Problem: Equatable {
        var quote: String
        var explanation: String
        var correction: String
    }

    struct Report: Equatable {
        var problems: [Problem]
        /// The whole sentence with the problems fixed; nil when nothing differs.
        var corrected: String?

        /// How many things the card lists, at least one if only a rewrite came back.
        var count: Int { problems.isEmpty ? (corrected == nil ? 0 : 1) : problems.count }
    }

    private static var cache: [String: Report] = [:]
    private static var order: [String] = []
    private static let cacheLimit = 32
    private static let maximumEdit = 4

    /// Identifies a check: the same sentence reads differently per meaning language.
    static func key(_ sentence: String, _ language: GlossLanguage) -> String {
        language.rawValue + "\n" + sentence
    }

    @MainActor
    static func cached(_ sentence: String, language: GlossLanguage) -> Report? {
        cache[key(sentence, language)]
    }

    /// `cost` rates how unlikely a sentence is from corpus statistics
    /// (`NihongoDictionary.sentenceCost`); a fix it does not find clearly likelier
    /// than the sentence is dropped.
    @MainActor
    static func check(_ sentence: String, language: GlossLanguage, cost: (String) -> Int? = { _ in nil }) async -> Report? {
        if let report = cached(sentence, language: language) { return report }
        guard var report = await ask(sentence, language: language) else { return nil }
        if let corrected = report.corrected, !isLikelier(corrected, than: sentence, cost: cost) {
            report = Report(problems: [], corrected: nil)
        }
        let key = key(sentence, language)
        if cache.updateValue(report, forKey: key) == nil { order.append(key) }
        if order.count > cacheLimit { cache[order.removeFirst()] = nil }
        return report
    }

    /// Keeps what can be shown: a correct verdict drops everything else, and a
    /// problem or rewrite that changes nothing, or is not explained in the
    /// meaning language, is dropped.
    static func report(sentence: String, language: GlossLanguage, isCorrect: Bool, problems: [Problem], corrected: String) -> Report {
        guard !isCorrect else { return Report(problems: [], corrected: nil) }
        func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let kept = problems
            .map { Problem(quote: clean($0.quote), explanation: clean($0.explanation), correction: clean($0.correction)) }
            .filter { language.accepts($0.explanation) && $0.quote != $0.correction && sentence.contains($0.quote) }
        var whole = clean(corrected)
        if whole.isEmpty || whole == clean(sentence) {
            // Fall back on the problems' own replacements.
            whole = kept.reduce(clean(sentence)) { text, problem in
                problem.quote.isEmpty ? text : text.replacingOccurrences(of: problem.quote, with: problem.correction)
            }
        }
        let original = clean(sentence)
        // Basic mistakes take a few characters to fix (を → が, 楽しいでした → 楽しかったです),
        // or the same words in another order. Zhong measured bigger rewrites as nearly all
        // damage, and so was dropping a word that adds meaning (私も行く → 私は行く).
        guard !whole.isEmpty, whole != original,
              editDistance(whole, original) <= maximumEdit || isReordering(whole, of: original),
              !losesMeaningWord(whole, from: original) else { return Report(problems: [], corrected: nil) }
        return Report(problems: kept, corrected: whole)
    }

    /// How much likelier (in `sentenceCost` units, 100 × -ln) a fix must make
    /// the sentence. Kept from Zhong, where it was measured; the Japanese
    /// dictionary has no sentence statistics yet, so `cost` gives nil and the fix stands.
    static let minimumGain = 300

    /// Whether corpus statistics back the model's fix. Without them (an older
    /// database) the fix stands, as before. A fix that writes characters other
    /// than Japanese ones the sentence did not have (七時 → 7時) is not grammar.
    static func isLikelier(_ fixed: String, than original: String, cost: (String) -> Int?) -> Bool {
        let added = Set(NaturalPhrasing.words(fixed)).subtracting(NaturalPhrasing.words(original))
        guard added.allSatisfy(\.isJapanese) else { return false }
        guard let before = cost(original), let after = cost(fixed) else { return true }
        return before - after >= minimumGain
    }

    private static func prompt(_ sentence: String, _ language: GlossLanguage) -> String {
        language.promptText("Câu: ", "Sentence: ") + sentence
    }

    private static func ask(_ sentence: String, language: GlossLanguage) async -> Report? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            let session = LanguageModelSession(instructions: instructions(language))
            do {
                let response = try await session.respond(to: prompt(sentence, language),
                                                         generating: GrammarVerdict.self,
                                                         options: GenerationOptions(sampling: .greedy))
                let verdict = response.content
                return report(sentence: sentence, language: language, isCorrect: verdict.isCorrect,
                              problems: verdict.problems.map {
                                  Problem(quote: $0.quote, explanation: $0.explanation, correction: $0.correction)
                              },
                              corrected: verdict.correctedSentence)
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    // Measured on 10 wrong and 22 correct sentences. Asking for real errors
    // flagged 12 correct ones. A closed list of errors flagged nothing at all.
    // This wording caught the most and flagged the fewest, but keep the examples:
    // without them it reads unfamiliar words as mistakes. Change it only with a
    // re-test, and in the explanation language, or it explains in Japanese.
    static func instructions(_ language: GlossLanguage) -> String {
        language == .vietnamese ? """
            Bạn kiểm tra câu tiếng Nhật của người học. Hầu hết câu đều đúng. Chỉ trả lời isCorrect = false \
            khi câu mắc lỗi ngữ pháp cơ bản mà người học N5-N4 cũng thấy ngay, như: 大きいな家, 図書館に勉強します, \
            猫を好きです, 楽しいでした, 行くです. Từ ngữ bạn thấy lạ hoặc không quen vẫn là đúng. \
            Ví dụ câu đúng: 私も行きます, 今日はいい天気ですね, 彼は背が高い, ご飯食べた？, 明日は行かないよ. \
            Nếu đúng: isCorrect = true, problems rỗng, correctedSentence là câu gốc. \
            explanation bằng tiếng Việt, tối đa 15 từ.
            """ : """
            You check a learner's Japanese sentence. Most sentences are correct. Answer isCorrect = false only \
            when the sentence has a basic grammar error that even an N5-N4 student would spot, such as: \
            大きいな家, 図書館に勉強します, 猫を好きです, 楽しいでした, 行くです. Words that look odd or unfamiliar \
            to you are still correct, and so is casual speech. Examples of correct sentences: 私も行きます, \
            今日はいい天気ですね, 彼は背が高い, ご飯食べた？, 明日は行かないよ. If correct: isCorrect = true, problems empty, correctedSentence is the \
            original. Write each explanation in \(language.englishName), at most 15 words.
            """
    }

    /// Words a basic fix never removes: they add meaning, not grammar.
    private static let meaningWords = ["も", "だけ", "しか", "まで", "こそ", "さえ", "ない", "ません", "ず", "もう", "まだ", "とても", "全然"]

    /// Whether `fixed` has fewer of the words a basic fix never removes.
    static func losesMeaningWord(_ fixed: String, from original: String) -> Bool {
        func count(_ word: String, _ text: String) -> Int { text.components(separatedBy: word).count - 1 }
        return meaningWords.contains { count($0, original) > count($0, fixed) }
    }

    /// Whether `fixed` has exactly the words of `original`, moved around
    /// (punctuation aside).
    static func isReordering(_ fixed: String, of original: String) -> Bool {
        let a = NaturalPhrasing.words(fixed), b = NaturalPhrasing.words(original)
        return a != b && a.sorted() == b.sorted()
    }

    /// Characters to change to get from one sentence to the other.
    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (x == y ? 0 : 1))
                diagonal = above
            }
        }
        return row[b.count]
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GrammarVerdict {
    @Guide(description: "True when the sentence has no errors")
    var isCorrect: Bool
    @Guide(description: "Each error; empty when correct", .maximumCount(3))
    var problems: [GrammarProblem]
    @Guide(description: "The whole sentence in Japanese with every error fixed")
    var correctedSentence: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GrammarProblem {
    @Guide(description: "The wrong words, copied exactly from the sentence")
    var quote: String
    @Guide(description: "Why it is wrong. Not in Japanese.")
    var explanation: String
    @Guide(description: "The words in Japanese that should replace the quote")
    var correction: String
}
#endif
