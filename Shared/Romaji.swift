import Foundation

/// Romaji to kana, as Apple's and Google's Japanese keyboards convert it.
/// tools/romaji.py is the reference, with its tests; keep the two the same.
/// - double consonants give っ (kitte → きって, matcha → まっちゃ);
/// - n before a consonant other than y gives ん; "nn" and "n'" give ん, but "nn"
///   before a vowel or y keeps the second n for the next syllable, so both
///   konnichiha and konnnichiha give こんにちは;
/// - x or l before a vowel, ya/yu/yo, tu/tsu or wa gives the small kana;
/// - "-" gives ー.
/// Letters that may still become kana stay as letters at the end (kak → かk).
enum Romaji {
    struct Piece: Equatable {
        var romaji: String
        var kana: String
    }

    static let vowels: Set<Character> = ["a", "i", "u", "e", "o"]

    static let table: [String: String] = {
        var table: [String: String] = [
            "a": "あ", "i": "い", "u": "う", "e": "え", "o": "お",
            "ka": "か", "ki": "き", "ku": "く", "ke": "け", "ko": "こ",
            "ga": "が", "gi": "ぎ", "gu": "ぐ", "ge": "げ", "go": "ご",
            "sa": "さ", "si": "し", "shi": "し", "su": "す", "se": "せ", "so": "そ",
            "za": "ざ", "zi": "じ", "ji": "じ", "zu": "ず", "ze": "ぜ", "zo": "ぞ",
            "ta": "た", "ti": "ち", "chi": "ち", "tu": "つ", "tsu": "つ", "te": "て", "to": "と",
            "da": "だ", "di": "ぢ", "du": "づ", "de": "で", "do": "ど",
            "na": "な", "ni": "に", "nu": "ぬ", "ne": "ね", "no": "の",
            "ha": "は", "hi": "ひ", "hu": "ふ", "fu": "ふ", "he": "へ", "ho": "ほ",
            "ba": "ば", "bi": "び", "bu": "ぶ", "be": "べ", "bo": "ぼ",
            "pa": "ぱ", "pi": "ぴ", "pu": "ぷ", "pe": "ぺ", "po": "ぽ",
            "ma": "ま", "mi": "み", "mu": "む", "me": "め", "mo": "も",
            "ya": "や", "yu": "ゆ", "yo": "よ", "ye": "いぇ",
            "ra": "ら", "ri": "り", "ru": "る", "re": "れ", "ro": "ろ",
            "wa": "わ", "wi": "うぃ", "we": "うぇ", "wo": "を", "wu": "う",
            "va": "ゔぁ", "vi": "ゔぃ", "vu": "ゔ", "ve": "ゔぇ", "vo": "ゔぉ",
            "ca": "か", "ci": "し", "cu": "く", "ce": "せ", "co": "こ",
            "qa": "くぁ", "qi": "くぃ", "qu": "く", "qe": "くぇ", "qo": "くぉ",
            "fa": "ふぁ", "fi": "ふぃ", "fe": "ふぇ", "fo": "ふぉ", "fyu": "ふゅ",
            "sha": "しゃ", "shu": "しゅ", "she": "しぇ", "sho": "しょ",
            "cha": "ちゃ", "chu": "ちゅ", "che": "ちぇ", "cho": "ちょ",
            "ja": "じゃ", "ju": "じゅ", "je": "じぇ", "jo": "じょ",
            "tsa": "つぁ", "tsi": "つぃ", "tse": "つぇ", "tso": "つぉ",
            "thi": "てぃ", "thu": "てゅ", "dhi": "でぃ", "dhu": "でゅ",
            "twu": "とぅ", "dwu": "どぅ",
            "xa": "ぁ", "xi": "ぃ", "xu": "ぅ", "xe": "ぇ", "xo": "ぉ",
            "la": "ぁ", "li": "ぃ", "lu": "ぅ", "le": "ぇ", "lo": "ぉ",
            "xya": "ゃ", "xyu": "ゅ", "xyo": "ょ", "lya": "ゃ", "lyu": "ゅ", "lyo": "ょ",
            "xtu": "っ", "ltu": "っ", "xtsu": "っ", "ltsu": "っ", "xwa": "ゎ", "lwa": "ゎ",
            "xka": "ゕ", "xke": "ゖ",
            "-": "ー",
        ]
        let heads: [(String, String)] = [("k", "き"), ("g", "ぎ"), ("s", "し"), ("z", "じ"), ("t", "ち"), ("c", "ち"),
                                          ("d", "ぢ"), ("n", "に"), ("h", "ひ"), ("b", "び"), ("p", "ぴ"), ("m", "み"),
                                          ("r", "り"), ("j", "じ")]
        for (head, kana) in heads {
            for (vowel, small) in [("a", "ゃ"), ("u", "ゅ"), ("o", "ょ")] where table[head + "y" + vowel] == nil {
                table[head + "y" + vowel] = kana + small
            }
            if table[head + "yi"] == nil { table[head + "yi"] = kana + "ぃ" }
            if table[head + "ye"] == nil { table[head + "ye"] = kana + "ぇ" }
        }
        return table
    }()

    static let prefixes: Set<String> = {
        var prefixes = Set<String>()
        for key in table.keys {
            for length in 1...key.count { prefixes.insert(String(key.prefix(length))) }
        }
        return prefixes
    }()

    private static let longest = table.keys.map(\.count).max() ?? 4

    /// The pieces in order, and the letters still pending at the end.
    static func segments(_ raw: String) -> (pieces: [Piece], pending: String) {
        let chars = Array(raw)
        var out: [Piece] = []
        var i = 0
        let n = chars.count
        while i < n {
            let c = chars[i]
            if c == "n" {
                let next: Character? = i + 1 < n ? chars[i + 1] : nil
                if next == "'" { out.append(Piece(romaji: "n'", kana: "ん")); i += 2; continue }
                if next == "n" {
                    let after: Character? = i + 2 < n ? chars[i + 2] : nil
                    if let after, vowels.contains(after) || after == "y" {
                        out.append(Piece(romaji: "n", kana: "ん")); i += 1; continue
                    }
                    out.append(Piece(romaji: "nn", kana: "ん")); i += 2; continue
                }
                if let next, !vowels.contains(next), next != "y" {
                    out.append(Piece(romaji: "n", kana: "ん")); i += 1; continue
                }
                if next == nil { return (out, "n") }
            }
            // Double consonant: kk, ss, tt... and tch for っち.
            if c.isLetter, c.isASCII, !vowels.contains(c), c != "n", i + 1 < n, chars[i + 1] == c {
                out.append(Piece(romaji: String(c), kana: "っ")); i += 1; continue
            }
            if c == "t", i + 2 < n, chars[i + 1] == "c", chars[i + 2] == "h" {
                out.append(Piece(romaji: "t", kana: "っ")); i += 1; continue
            }
            var matched = false
            for length in stride(from: min(longest, n - i), through: 1, by: -1) {
                let piece = String(chars[i..<i + length])
                if let kana = table[piece] {
                    out.append(Piece(romaji: piece, kana: kana))
                    i += length
                    matched = true
                    break
                }
            }
            if matched { continue }
            let rest = String(chars[i...])
            if prefixes.contains(rest) { return (out, rest) }
            out.append(Piece(romaji: String(c), kana: String(c)))
            i += 1
        }
        return (out, "")
    }

    /// The kana for typed romaji, pending letters left as they are.
    static func kana(_ raw: String) -> String {
        let (pieces, pending) = segments(raw)
        return pieces.map(\.kana).joined() + pending
    }

    /// Whether `raw` reads as romaji: every letter becomes kana, the last few
    /// may still be pending. ppt and pdf do not; ok (お + k…) and bug (ぶ + g…) do.
    static func isRomaji(_ raw: String) -> Bool {
        !raw.isEmpty && segments(raw).pieces.allSatisfy { $0.kana.allSatisfy(\.isJapanese) }
    }

    /// The finished kana and the pending letters, apart.
    static func split(_ raw: String) -> (kana: String, pending: String) {
        let (pieces, pending) = segments(raw)
        return (pieces.map(\.kana).joined(), pending)
    }

    /// How many letters of `raw` the first `count` kana stand for; nil when a
    /// piece of kana would be cut (it never is at a word's edge).
    static func letters(_ raw: String, forKana count: Int) -> Int? {
        let (pieces, _) = segments(raw)
        var kana = 0, letters = 0
        for piece in pieces {
            if kana == count { return letters }
            kana += piece.kana.count
            letters += piece.romaji.count
            if kana > count { return nil }
        }
        return kana == count ? letters : nil
    }

    /// Which letters could come next without leaving romaji (bit 0 = a), to
    /// enlarge the likely keys. All letters when nothing is pending.
    static func nextLetters(_ raw: String) -> UInt32 {
        let pending = split(raw).pending
        guard !pending.isEmpty else { return (1 << 26) - 1 }
        var mask: UInt32 = 0
        for (offset, scalar) in "abcdefghijklmnopqrstuvwxyz".unicodeScalars.enumerated() {
            let candidate = pending + String(Character(scalar))
            if prefixes.contains(candidate) || pending == String(Character(scalar)) || pending == "n" {
                mask |= 1 << UInt32(offset)
            }
        }
        return mask == 0 ? (1 << 26) - 1 : mask
    }

    // MARK: Kana

    static func katakana(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            (0x3041...0x3096).contains(scalar.value) ? Unicode.Scalar(scalar.value + 0x60)! : scalar
        }))
    }

    static func hiragana(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            (0x30A1...0x30F6).contains(scalar.value) ? Unicode.Scalar(scalar.value - 0x60)! : scalar
        }))
    }

    private static let reverse: [String: String] = {
        var reverse: [String: String] = [:]
        let skipped: Set<String> = ["ca", "ci", "cu", "ce", "co", "si", "zi", "ti", "tu", "hu", "di", "du", "wu",
                                    "jya", "jyu", "jyo", "sya", "syu", "syo", "zya", "zyu", "zyo", "tya", "tyu", "tyo",
                                    "cya", "cyu", "cyo", "jyi", "jye", "syi", "sye", "zyi", "zye", "tyi", "tye", "cyi", "cye"]
        let keys = table.keys.sorted { ($0.count, $0) > ($1.count, $1) }
        for key in keys {
            if key.hasPrefix("x") || key.hasPrefix("l") || key.hasPrefix("q") || skipped.contains(key) { continue }
            if reverse[table[key]!] == nil { reverse[table[key]!] = key }
        }
        let fixed = ["し": "shi", "ち": "chi", "つ": "tsu", "ふ": "fu", "じ": "ji", "ぢ": "ji", "づ": "zu",
                     "ぁ": "xa", "ぃ": "xi", "ぅ": "xu", "ぇ": "xe", "ぉ": "xo", "ゃ": "xya", "ゅ": "xyu", "ょ": "xyo",
                     "ゎ": "xwa", "っ": "xtsu", "を": "wo", "ー": "-"]
        reverse.merge(fixed) { _, new in new }
        return reverse
    }()

    private static func piece(_ text: [Character], _ i: Int) -> (String, Int) {
        for length in [2, 1] where i + length <= text.count {
            if let romaji = reverse[String(text[i..<i + length])] { return (romaji, length) }
        }
        return ("", 1)
    }

    /// Hepburn-like romaji for kana: for hints (とうきょう is toukyou), or with
    /// `typing`, letters that convert back to the same kana (ん as n').
    static func romaji(_ kana: String, typing: Bool = false) -> String {
        let text = Array(hiragana(kana))
        // Hints read ぢ and づ as ji and zu; typing needs di and du to get them back.
        func spell(_ i: Int) -> (String, Int) {
            if typing, text[i] == "ぢ" || text[i] == "づ", i + 1 >= text.count || !"ゃゅょ".contains(text[i + 1]) {
                return (text[i] == "ぢ" ? "di" : "du", 1)
            }
            return piece(text, i)
        }
        var out = ""
        var i = 0
        while i < text.count {
            let c = text[i]
            if c == "っ", i + 1 < text.count {
                let next = spell(i + 1).0
                if let first = next.first, first.isLetter, !vowels.contains(first), first != "n" {
                    out += next.hasPrefix("ch") ? "t" : String(first)
                    i += 1
                    continue
                }
            }
            if c == "ん" {
                let next = i + 1 < text.count ? piece(text, i + 1).0 : ""
                if typing {
                    out += "n'"
                } else {
                    out += next.first.map { vowels.contains($0) || $0 == "y" } == true ? "n'" : "n"
                }
                i += 1
                continue
            }
            let (romaji, length) = spell(i)
            out += romaji.isEmpty ? String(c) : romaji
            i += max(length, 1)
        }
        return out
    }
}

extension Character {
    /// Kanji: CJK unified ideographs, extension A, the compatibility block, and 々.
    var isKanji: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3005, 0x3006, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3134F: return true
        default: return false
        }
    }

    var isHiragana: Bool { unicodeScalars.first.map { (0x3041...0x309F).contains($0.value) } ?? false }
    var isKatakana: Bool { unicodeScalars.first.map { (0x30A0...0x30FF).contains($0.value) } ?? false }

    /// Written Japanese: kanji, kana or the long vowel mark.
    var isJapanese: Bool { isKanji || isHiragana || isKatakana }
}
