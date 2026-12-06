import Foundation

/// Takes a conjugated verb or adjective back to its dictionary forms, so written
/// text can be looked up word by word (食べました → 食べる, 高かった → 高い).
/// It only proposes forms; NihongoDictionary keeps the first that is a word.
/// tools/deinflect.py is the reference with its tests.
enum Deinflector {
    struct Base: Equatable {
        /// The dictionary form proposed.
        var word: String
        /// The endings swapped, first to last: (as written, dictionary form).
        var steps: [Step]

        struct Step: Equatable {
            var from: String
            var to: String
        }

        /// The reading of the form as written, from the dictionary form's reading:
        /// たべる with ました for る gives たべました. Nil when an ending is kanji.
        func reading(_ baseReading: String) -> String? {
            var reading = baseReading
            for step in steps.reversed() {
                let from = Deinflector.kana(step.from, base: false), to = Deinflector.kana(step.to, base: true)
                guard to.allSatisfy({ !$0.isKanji }), from.allSatisfy({ !$0.isKanji }),
                      reading.hasSuffix(to) else { return nil }
                reading = String(reading.dropLast(to.count)) + from
            }
            return reading
        }
    }

    /// (as written, dictionary form): the endings, longest first.
    static let rules: [(String, String)] = {
        var rules: [(String, String)] = []
        // Godan rows: the i-, a-, e- and o-stem kana of each dictionary ending.
        let godan: [(u: String, i: String, a: String, e: String, o: String, te: String, ta: String)] = [
            ("く", "き", "か", "け", "こ", "いて", "いた"), ("ぐ", "ぎ", "が", "げ", "ご", "いで", "いだ"),
            ("す", "し", "さ", "せ", "そ", "して", "した"), ("つ", "ち", "た", "て", "と", "って", "った"),
            ("ぬ", "に", "な", "ね", "の", "んで", "んだ"), ("ぶ", "び", "ば", "べ", "ぼ", "んで", "んだ"),
            ("む", "み", "ま", "め", "も", "んで", "んだ"), ("る", "り", "ら", "れ", "ろ", "って", "った"),
            ("う", "い", "わ", "え", "お", "って", "った"),
        ]
        let polite = ["ます", "ました", "ません", "ませんでした", "ましょう", "まして"]
        for row in godan {
            for ending in polite { rules.append((row.i + ending, row.u)) }
            rules.append((row.i + "たい", row.u))
            rules.append((row.i + "ながら", row.u))
            rules.append((row.i + "そう", row.u))
            rules.append((row.te, row.u))
            rules.append((row.ta, row.u))
            rules.append((row.ta + "ら", row.u))
            rules.append((row.a + "ない", row.u))
            rules.append((row.a + "ず", row.u))
            rules.append((row.a + "れる", row.u))
            rules.append((row.a + "せる", row.u))
            rules.append((row.e + "る", row.u))
            rules.append((row.e + "ば", row.u))
            rules.append((row.o + "う", row.u))
        }
        // Ichidan verbs, and the endings every verb shares once it is in another form.
        for ending in polite { rules.append((ending, "る")) }
        rules += [("たい", "る"), ("ながら", "る"), ("そう", "る"), ("て", "る"), ("た", "る"), ("たら", "る"),
                  ("ない", "る"), ("ず", "る"), ("られる", "る"), ("させる", "る"), ("れば", "る"), ("よう", "る"),
                  ("ている", "て"), ("ています", "て"), ("ていた", "て"), ("ていました", "て"), ("てる", "て"),
                  ("でいる", "で"), ("でいます", "で"), ("でいた", "で"), ("でる", "で"),
                  ("てしまう", "て"), ("てしまった", "て"), ("ちゃう", "る"), ("ちゃった", "る"),
                  ("ておく", "て"), ("てみる", "て"), ("てください", "て"), ("でください", "で"),
                  ("なかった", "ない"), ("なくて", "ない"), ("なければ", "ない"), ("ないで", "ない")]
        // する and くる.
        for ending in polite { rules.append(("し" + ending, "する")); rules.append(("き" + ending, "くる")); rules.append(("来" + ending, "来る")) }
        rules += [("して", "する"), ("した", "する"), ("しない", "する"), ("しよう", "する"), ("させる", "する"),
                  ("される", "する"), ("したい", "する"), ("すれば", "する"), ("しながら", "する"),
                  ("きて", "くる"), ("きた", "くる"), ("こない", "くる"), ("こよう", "くる"), ("これる", "くる"),
                  ("来て", "来る"), ("来た", "来る"), ("来ない", "来る"), ("来よう", "来る"), ("来れる", "来る"),
                  ("行って", "行く"), ("行った", "行く"), ("いって", "いく"), ("いった", "いく")]
        // い-adjectives.
        rules += [("かった", "い"), ("くない", "い"), ("くなかった", "い"), ("くて", "い"), ("ければ", "い"),
                  ("く", "い"), ("さ", "い"), ("そう", "い"), ("すぎる", "い"), ("かったら", "い"),
                  ("くありません", "い"), ("いです", "い"), ("よかった", "いい"), ("よくない", "いい"), ("よくて", "いい")]
        // な-adjectives and nouns with the copula.
        rules += [("な", ""), ("に", ""), ("だ", ""), ("です", ""), ("でした", ""), ("だった", ""), ("では", ""),
                  ("じゃない", ""), ("ではない", ""), ("ではありません", ""), ("じゃありません", "")]
        // Longest ending first; equal lengths keep the order above.
        return rules.enumerated().sorted { ($0.element.0.count, -$0.offset) > ($1.element.0.count, -$1.offset) }.map(\.element)
    }()

    /// An ending spelled with its kanji, in kana: 来 reads き, こ or く by what
    /// follows it (来ます, 来ない, 来る); 行 reads い.
    static func kana(_ text: String, base: Bool) -> String {
        guard let first = text.first, first == "来" || first == "行" else { return text }
        let rest = String(text.dropFirst())
        if first == "行" { return "い" + rest }
        if base { return "く" + rest }
        return (["な", "よ", "れ"].contains(rest.first.map(String.init) ?? "") ? "こ" : "き") + rest
    }

    /// Dictionary forms `text` may come from, nearest first, at most three swaps deep.
    static func bases(_ text: String) -> [Base] {
        var out: [Base] = []
        var seen: Set<String> = [text]
        var frontier = [Base(word: text, steps: [])]
        for _ in 0..<3 {
            var next: [Base] = []
            for base in frontier {
                // Endings spelled with their kanji (行った) may be the whole word.
                for (from, to) in rules where base.word.hasSuffix(from)
                    && (base.word.count > from.count || from.contains(where: \.isKanji)) {
                    let word = String(base.word.dropLast(from.count)) + to
                    guard !word.isEmpty, seen.insert(word).inserted else { continue }
                    let found = Base(word: word, steps: base.steps + [Base.Step(from: from, to: to)])
                    out.append(found)
                    next.append(found)
                }
            }
            frontier = next
            if frontier.isEmpty { break }
        }
        return out
    }
}
