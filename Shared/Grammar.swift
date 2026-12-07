import Foundation

/// Grammar review over a Japanese sentence: likely learner mistakes (with a fix
/// when one is safe to apply) and the grammar points the sentence uses.
/// Rules live in grammar.json (tools/make_grammar.py), tested by tools/test_grammar.py.
final class Grammar {
    struct Finding {
        enum Kind { case issue, pattern }
        var kind: Kind
        var id: String
        /// JLPT level: 5 is N5, 1 is N1.
        var level: Int
        var title: String
        var note: String
        /// Range of the matched text in the checked string.
        var range: Range<String.Index>
        var matched: String
        /// Replacement for `matched`, when the rule has one.
        var fix: String?

        var levelName: String { "N\(level)" }
    }

    private struct Rule {
        var id: String
        var level: Int
        var regex: NSRegularExpression
        var fix: String?
        /// Fixes by the exact text matched, for rules whose fix is a lookup (書きて → 書いて).
        var fixes: [String: String]
        var title: [String: String]
        var note: [String: String]
    }

    static let shared = Grammar()

    private var issues: [Rule] = []
    private var patterns: [Rule] = []
    private var counterRegex: NSRegularExpression?
    private var counterNouns: [String: [String]] = [:]
    private var counterTitle: [String: String] = [:]
    private var counterNote: [String: String] = [:]

    private init() {
        guard let url = Self.locate(),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        issues = Self.rules(json["issues"])
        patterns = Self.rules(json["patterns"])
        if let counters = json["counters"] as? [String: Any],
           let numbers = counters["numbers"] as? String,
           let words = counters["counters"] as? String,
           let nouns = counters["nouns"] as? [String: String] {
            counterNouns = nouns.mapValues { $0.components(separatedBy: "|") }
            counterRegex = try? NSRegularExpression(pattern: "(\(numbers))([\(words)])の")
            counterTitle = counters["title"] as? [String: String] ?? [:]
            counterNote = counters["note"] as? [String: String] ?? [:]
        }
    }

    private static func locate() -> URL? {
        if let url = Bundle.main.url(forResource: "grammar", withExtension: "json") { return url }
        let plugins = Bundle.main.builtInPlugInsURL?.appendingPathComponent("NihongoKeyboard.appex")
        return plugins.flatMap { Bundle(url: $0)?.url(forResource: "grammar", withExtension: "json") }
    }

    private static func rules(_ value: Any?) -> [Rule] {
        (value as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["id"] as? String, let pattern = item["regex"] as? String,
                  let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            return Rule(id: id, level: item["level"] as? Int ?? 5, regex: regex,
                        fix: (item["fix"] as? String).map(Self.template),
                        fixes: item["fixes"] as? [String: String] ?? [:],
                        title: item["title"] as? [String: String] ?? [:],
                        note: item["note"] as? [String: String] ?? [:])
        }
    }

    /// grammar.json writes group references as \1, as Python does; NSRegularExpression wants $1.
    private static func template(_ fix: String) -> String {
        fix.replacingOccurrences(of: #"\\(\d)"#, with: "\\$$1", options: .regularExpression)
    }

    /// Issues first, in text order, then the grammar points used.
    func review(_ text: String, language: GlossLanguage) -> [Finding] {
        // Notes are in English and Vietnamese; the others show the English.
        let lang = language.rawValue
        let whole = NSRange(text.startIndex..., in: text)
        var found: [Finding] = []
        for rule in issues {
            for match in rule.regex.matches(in: text, range: whole) {
                guard let range = Range(match.range, in: text) else { continue }
                let matched = String(text[range])
                let fix = rule.fixes[matched] ?? rule.fix.map {
                    rule.regex.replacementString(for: match, in: text, offset: 0, template: $0)
                }
                found.append(Finding(kind: .issue, id: rule.id, level: rule.level, title: rule.title[lang] ?? rule.title["en"] ?? rule.id,
                                     note: rule.note[lang] ?? rule.note["en"] ?? "", range: range, matched: matched, fix: fix))
            }
        }
        if let counterRegex {
            for match in counterRegex.matches(in: text, range: whole) {
                guard let number = Range(match.range(at: 1), in: text),
                      let counter = Range(match.range(at: 2), in: text),
                      let matched = Range(match.range, in: text),
                      let finding = counterFinding(text, number: number, counter: counter, end: matched.upperBound, language: lang)
                else { continue }
                found.append(finding)
            }
        }
        found.sort { $0.range.lowerBound < $1.range.lowerBound }
        for rule in patterns {
            guard let match = rule.regex.firstMatch(in: text, range: whole),
                  let range = Range(match.range, in: text) else { continue }
            found.append(Finding(kind: .pattern, id: rule.id, level: rule.level, title: rule.title[lang] ?? rule.title["en"] ?? rule.id,
                                 note: rule.note[lang] ?? rule.note["en"] ?? "", range: range, matched: String(text[range]), fix: nil))
        }
        return found
    }

    /// A counter that does not fit the noun after の, judged on the longest noun
    /// the table knows that is a whole word: 三個の本 is wrong, 一杯の牛乳 is not
    /// about 牛. つ counts anything.
    private func counterFinding(_ text: String, number: Range<String.Index>, counter: Range<String.Index>,
                                end: String.Index, language lang: String) -> Finding? {
        let used = String(text[counter])
        guard used != "つ" else { return nil }
        let rest = text[end...]
        for length in stride(from: 4, through: 1, by: -1) where rest.count >= length {
            let noun = String(rest.prefix(length))
            guard let allowed = counterNouns[noun] else { continue }
            if let next = rest.dropFirst(length).first, next.isKanji { continue }
            guard !allowed.contains(used), let best = allowed.first else { return nil }
            let range = number.lowerBound..<text.index(end, offsetBy: length)
            let note = (counterNote[lang] ?? counterNote["en"] ?? "%1$@ → %2$@")
                .replacingOccurrences(of: "%1$@", with: noun)
                .replacingOccurrences(of: "%2$@", with: allowed.joined(separator: " / "))
            return Finding(kind: .issue, id: "counter", level: 5, title: counterTitle[lang] ?? counterTitle["en"] ?? "Counter",
                           note: note, range: range, matched: String(text[range]),
                           fix: String(text[number]) + best + "の" + noun)
        }
        return nil
    }

    /// The sentence around the cursor: back to the previous full stop, forward to the next.
    /// Works for text written with any keyboard: a Latin "." ends a sentence too,
    /// unless a letter or digit follows it straight away (3.5, e.g, nihongo.app).
    static func sentence(before: String, after: String) -> (text: String, cursorOffset: Int) {
        let all = Array(before + after)
        let cursor = before.count
        func isStop(_ i: Int) -> Bool {
            switch all[i] {
            case "。", "！", "？", "!", "?", "．", "\n": return true
            case ".":
                guard i + 1 < all.count else { return true }
                let next = all[i + 1]
                return !(next.isASCII && (next.isLetter || next.isNumber))
            default: return false
            }
        }
        /// Where the sentence holding `index` begins, after the last stop and the spaces that follow it.
        func begin(_ index: Int) -> Int {
            var start = index
            while start > 0, !isStop(start - 1) { start -= 1 }
            while start < index, all[start].isWhitespace { start += 1 }
            return start
        }
        var start = cursor
        while start > 0, !isStop(start - 1) { start -= 1 }
        var end = cursor
        while end < all.count, !isStop(end) { end += 1 }
        // Nothing of this sentence on either side of the cursor ("昨日は寒かった。|",
        // "Hello. |"): it is the sentence just finished, with its stop.
        let blank = { (r: Range<Int>) in all[r].allSatisfy(\.isWhitespace) }
        if blank(start..<cursor), blank(cursor..<end), start > 0, all[start - 1] != "\n" {
            let earlier = begin(start - 1)
            return (String(all[earlier..<cursor]), cursor - earlier)
        }
        start = begin(cursor)
        if end < all.count { end += 1 } // the stop that ends it
        return (String(all[start..<end]), cursor - start)
    }
}
