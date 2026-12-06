import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Who a sentence is written to. Politeness only means something for a
/// reader: 食べた？ is right for a friend and too familiar for a customer.
enum ToneAudience: String, CaseIterable {
    case friend, colleague, senior, customer

    private static let key = "toneAudience"

    /// The last one picked, kept for next time. Colleague by default: neither
    /// as loose as a friend nor as strict as a customer.
    static var saved: ToneAudience {
        get { GlossLanguage.defaults.string(forKey: key).flatMap(ToneAudience.init) ?? .colleague }
        set { GlossLanguage.defaults.set(newValue.rawValue, forKey: key) }
    }

    func title(_ language: GlossLanguage) -> String {
        let lang = language
        switch self {
        case .friend: return lang.text("Bạn bè", "Friend")
        case .colleague: return lang.text("Đồng nghiệp", "Colleague")
        case .senior: return lang.text("Cấp trên", "Boss")
        case .customer: return lang.text("Khách hàng", "Customer")
        }
    }

    /// For the model's prompt, in the explanation language.
    func describe(_ language: GlossLanguage) -> String {
        let lang = language
        switch self {
        case .friend: return lang.text("một người bạn thân", "a close friend")
        case .colleague: return lang.text("một đồng nghiệp", "a colleague")
        case .senior: return lang.text("cấp trên, thầy cô hoặc người lớn tuổi", "a boss, a teacher or an elder")
        case .customer: return lang.text("một khách hàng", "a customer")
        }
    }
}

/// How a sentence sounds, worst first.
enum ToneLevel: Int, Comparable {
    case rude, blunt, casual, neutral, polite

    static func < (a: ToneLevel, b: ToneLevel) -> Bool { a.rawValue < b.rawValue }

    func title(_ language: GlossLanguage) -> String {
        let lang = language
        switch self {
        case .rude: return lang.text("Thô lỗ", "Rude")
        case .blunt: return lang.text("Cộc lốc", "Blunt")
        case .casual: return lang.text("Suồng sã", "Too casual")
        case .neutral: return lang.text("Trung tính", "Neutral")
        case .polite: return lang.text("Lịch sự", "Polite")
        }
    }
}

/// The tone and politeness check, for Nihongo Pro with Apple Intelligence: how
/// a sentence sounds to its reader, from Apple's on-device model, with a
/// politer way to say it. Word-list rules were tried and dropped as too
/// inaccurate. Sentences stay in memory here, never in a log.
enum ToneCheck {
    struct Verdict: Equatable {
        var level: ToneLevel
        /// Whether that tone suits the reader.
        var suits: Bool
        var explanation: String
        /// A politer sentence; nil when the sentence already suits the reader.
        var politer: String?
    }

    private static func text(_ sentence: String) -> String {
        sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static var cache: [String: Verdict] = [:]
    private static var order: [String] = []
    private static let cacheLimit = 32

    static func key(_ sentence: String, _ audience: ToneAudience, _ language: GlossLanguage) -> String {
        language.rawValue + "|" + audience.rawValue + "\n" + sentence
    }

    @MainActor
    static func cached(_ sentence: String, audience: ToneAudience, language: GlossLanguage) -> Verdict? {
        cache[key(sentence, audience, language)]
    }

    /// The model's view, or why it could not give one.
    @MainActor
    static func check(_ sentence: String, audience: ToneAudience, language: GlossLanguage) async -> Result<Verdict, NaturalPhrasing.Failure> {
        if let verdict = cached(sentence, audience: audience, language: language) { return .success(verdict) }
        let result = await ask(sentence, audience: audience, language: language)
        if case .success(let verdict) = result {
            let key = key(sentence, audience, language)
            if cache.updateValue(verdict, forKey: key) == nil { order.append(key) }
            if order.count > cacheLimit { cache[order.removeFirst()] = nil }
        }
        return result
    }

    /// Keeps what can be shown: an explanation in the meaning language, and a
    /// politer sentence only when the original does not suit the reader and
    /// the new one is different Japanese.
    static func verdict(sentence: String, language: GlossLanguage, level: ToneLevel, suits: Bool,
                        explanation: String, politer: String) -> Verdict {
        let original = text(sentence), rewrite = text(politer), note = text(explanation)
        // A rude or blunt sentence never suits anyone, whatever the model says.
        let fits = suits && level >= .casual
        let keep = !fits && rewrite.contains(where: \.isJapanese) && rewrite != original
        return Verdict(level: level, suits: fits,
                       explanation: language.accepts(note) ? note : "",
                       politer: keep ? rewrite : nil)
    }

    private static func ask(_ sentence: String, audience: ToneAudience, language: GlossLanguage) async -> Result<Verdict, NaturalPhrasing.Failure> {
        let unavailable = NaturalPhrasing.Failure.unavailable(NaturalPhrasing.unavailableReason(language) ?? "")
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            guard NihongoPro.isActive, case .available = SystemLanguageModel.default.availability else {
                return .failure(unavailable)
            }
            let session = LanguageModelSession(instructions: instructions(language))
            do {
                let response = try await session.respond(to: prompt(sentence, audience, language),
                                                         generating: ToneVerdict.self,
                                                         options: GenerationOptions(samplingMode: .greedy))
                let answer = response.content
                return .success(verdict(sentence: sentence, language: language, level: answer.tone.level,
                                        suits: answer.suitsReader, explanation: answer.explanation,
                                        politer: answer.politerSentence))
            } catch {
                return .failure(.failed(language.text("Apple Intelligence không trả lời được câu này.", "Apple Intelligence could not answer for this sentence.")))
            }
        }
        #endif
        return .failure(unavailable)
    }

    static func prompt(_ sentence: String, _ audience: ToneAudience, _ language: GlossLanguage) -> String {
        language == .vietnamese
            ? "Người nhận: \(audience.describe(language))\nCâu: \(sentence)"
            : "Written to: \(audience.describe(.english))\nSentence: \(sentence)"
    }

    // In the explanation language, like GrammarCheck's: instructions in English
    // get Vietnamese learners explanations in English or Japanese.
    static func instructions(_ language: GlossLanguage) -> String {
        language == .vietnamese ? """
            Bạn là giáo viên tiếng Nhật, nhận xét giọng điệu và mức kính ngữ của một câu người học viết cho \
            một người nhận cụ thể. Đánh giá câu nghe thế nào với người nhận đó: rude (xúc phạm), blunt (ra lệnh \
            cộc lốc), casual (thể thường, quá suồng sã với người này), neutral (です/ます bình thường) hoặc polite \
            (kính ngữ phù hợp). Với bạn thân, thể thường như 食べた？ hay 早く来て là phù hợp. Với cấp trên hoặc \
            khách hàng, nên dùng です/ます và kính ngữ: いらっしゃいます, おっしゃる, いただけますか, \
            申し訳ございません. politerSentence: cùng ý đó viết lại bằng tiếng Nhật cho lịch sự và tự nhiên với \
            người nhận, giữ nguyên nội dung, không thêm thông tin mới. Nếu câu đã phù hợp, politerSentence là câu gốc. \
            explanation bằng tiếng Việt, tối đa 20 từ.
            """ : """
            You are a Japanese teacher commenting on the tone and level of politeness (keigo) of a sentence a \
            learner wrote to a particular person. Judge how it sounds to that person: rude (insulting), blunt \
            (a bare command), casual (plain form, too familiar for this person), neutral (ordinary です/ます) or \
            polite (fitting keigo). To a close friend, plain forms like 食べた？ or 早く来て are fine. To a boss \
            or a customer, use です/ます and keigo: いらっしゃいます, おっしゃる, いただけますか, 申し訳ございません. \
            politerSentence: the same message rewritten in Japanese so it is polite and natural for that person, \
            keeping the content and adding nothing new. If the sentence already suits them, politerSentence is the \
            original. Write the explanation in \(language.englishName), at most 20 words.
            """
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable
enum ToneVerdictLevel {
    case rude, blunt, casual, neutral, polite

    var level: ToneLevel {
        switch self {
        case .rude: return .rude
        case .blunt: return .blunt
        case .casual: return .casual
        case .neutral: return .neutral
        case .polite: return .polite
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct ToneVerdict {
    @Guide(description: "How the sentence sounds to the person it is written to")
    var tone: ToneVerdictLevel
    @Guide(description: "True when this tone suits that person")
    var suitsReader: Bool
    @Guide(description: "Why, in one short sentence. Not in Japanese.")
    var explanation: String
    @Guide(description: "The same message, polite and natural for that person, in Japanese")
    var politerSentence: String
}
#endif
