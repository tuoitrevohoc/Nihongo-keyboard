"""Romaji to kana, as the keyboard converts it (Shared/Romaji.swift is a port).

The rules follow Apple's and Google's Japanese keyboards:
- double consonants give っ (kitte → きって, matcha → まっちゃ);
- n before a consonant other than y gives ん; "nn" and "n'" give ん, but "nn"
  before a vowel or y keeps the second n for the next syllable, so both
  konnichiha and konnnichiha give こんにちは;
- x or l before a vowel, ya/yu/yo, tu/tsu or wa gives the small kana;
- "-" gives ー.
Letters that may still become kana stay as letters at the end (kak → かk).
"""

VOWELS = "aiueo"

_BASE = {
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
}

# The y-combinations: kya きゃ, sya しゃ, ...
for head, kana in {"k": "き", "g": "ぎ", "s": "し", "z": "じ", "t": "ち", "c": "ち", "d": "ぢ",
                   "n": "に", "h": "ひ", "b": "び", "p": "ぴ", "m": "み", "r": "り", "j": "じ"}.items():
    for vowel, small in (("a", "ゃ"), ("u", "ゅ"), ("o", "ょ")):
        _BASE.setdefault(head + "y" + vowel, kana + small)
    _BASE.setdefault(head + "yi", kana + "ぃ")
    _BASE.setdefault(head + "ye", kana + "ぇ")

TABLE = dict(_BASE)
PREFIXES = {key[:i] for key in TABLE for i in range(1, len(key) + 1)}
LONGEST = max(map(len, TABLE))


def segments(raw):
    """(romaji, kana) pieces in order, and the letters still pending at the end."""
    out = []
    i, n = 0, len(raw)
    while i < n:
        c = raw[i]
        if c == "n":
            nxt = raw[i + 1] if i + 1 < n else ""
            if nxt == "'":
                out.append(("n'", "ん")); i += 2; continue
            if nxt == "n":
                after = raw[i + 2] if i + 2 < n else ""
                if after and (after in VOWELS or after == "y"):
                    out.append(("n", "ん")); i += 1; continue
                out.append(("nn", "ん")); i += 2; continue
            if nxt and nxt not in VOWELS and nxt != "y":
                out.append(("n", "ん")); i += 1; continue
            if not nxt:
                return out, "n"
        # Double consonant: kk, ss, tt... (and tch for っち).
        if c.isalpha() and c not in VOWELS and c != "n" and i + 1 < n and raw[i + 1] == c:
            out.append((c, "っ")); i += 1; continue
        if c == "t" and raw[i + 1:i + 3] == "ch":
            out.append((c, "っ")); i += 1; continue
        for length in range(min(LONGEST, n - i), 0, -1):
            piece = raw[i:i + length]
            if piece in TABLE:
                out.append((piece, TABLE[piece])); i += length
                break
        else:
            rest = raw[i:]
            if rest in PREFIXES:
                return out, rest
            out.append((c, c)); i += 1
    return out, ""


def to_kana(raw):
    """The kana for typed romaji, pending letters left as they are."""
    parts, pending = segments(raw)
    return "".join(k for _, k in parts) + pending


def kana_part(raw):
    """Only the finished kana, and the pending letters, apart."""
    parts, pending = segments(raw)
    return "".join(k for _, k in parts), pending


def romaji_for_kana_prefix(raw, count):
    """How many letters of `raw` the first `count` kana stand for, or None
    when a piece of kana is split (it never is at a word's edge)."""
    parts, _ = segments(raw)
    kana = letters = 0
    for romaji, k in parts:
        if kana == count:
            return letters
        kana += len(k)
        letters += len(romaji)
        if kana > count:
            return None
    return letters if kana == count else None


def to_katakana(text):
    return "".join(chr(ord(c) + 0x60) if 0x3041 <= ord(c) <= 0x3096 else c for c in text)


def to_hiragana(text):
    return "".join(chr(ord(c) - 0x60) if 0x30A1 <= ord(c) <= 0x30F6 else c for c in text)


_REVERSE = {}
for key, value in sorted(TABLE.items(), key=lambda kv: (len(kv[0]), kv[0]), reverse=True):
    if key.startswith(("x", "l", "q")) or key in ("ca", "ci", "cu", "ce", "co", "si", "zi", "ti", "tu", "hu", "di", "du", "wu", "jya", "jyu", "jyo",
                                                        "sya", "syu", "syo", "zya", "zyu", "zyo", "tya", "tyu", "tyo",
                                                        "cya", "cyu", "cyo", "jyi", "jye", "syi", "sye", "zyi", "zye",
                                                        "tyi", "tye", "cyi", "cye"):
        continue
    _REVERSE.setdefault(value, key)
_REVERSE.update({"し": "shi", "ち": "chi", "つ": "tsu", "ふ": "fu", "じ": "ji", "ぢ": "ji", "づ": "zu",
                 "ぁ": "xa", "ぃ": "xi", "ぅ": "xu", "ぇ": "xe", "ぉ": "xo", "ゃ": "xya", "ゅ": "xyu", "ょ": "xyo",
                 "ゎ": "xwa", "っ": "xtsu", "を": "wo", "ー": "-"})


def to_romaji(kana, typing=False):
    """Hepburn-like romaji for kana: for hints (tōkyō is written toukyou), or with
    `typing`, letters that convert back to the same kana (ん as n')."""
    text = to_hiragana(kana)

    def spell(i):
        # Hints read ぢ and づ as ji and zu; typing needs di and du to get them back.
        if typing and text[i] in "ぢづ" and (i + 1 >= len(text) or text[i + 1] not in "ゃゅょ"):
            return ("di" if text[i] == "ぢ" else "du"), 1
        return _piece(text, i)

    out, i = [], 0
    while i < len(text):
        c = text[i]
        if c == "っ" and i + 1 < len(text):
            nxt = spell(i + 1)[0]
            if nxt and nxt[0].isalpha() and nxt[0] not in VOWELS and nxt[0] != "n":
                out.append("t" if nxt.startswith("ch") else nxt[0]); i += 1; continue
        if c == "ん":
            nxt = text[i + 1] if i + 1 < len(text) else ""
            nxt_r = _piece(text, i + 1)[0] if nxt else ""
            if typing:
                out.append("n'")
            else:
                out.append("n'" if nxt_r and (nxt_r[0] in VOWELS or nxt_r[0] == "y") else "n")
            i += 1; continue
        piece, length = spell(i)
        out.append(piece if piece else c)
        i += max(length, 1)
    return "".join(out)


def _piece(text, i):
    for length in (2, 1):
        chunk = text[i:i + length]
        if chunk in _REVERSE:
            return _REVERSE[chunk], length
    return "", 1


if __name__ == "__main__":
    tests = {
        "konnichiha": "こんにちは", "konnnichiha": "こんにちは", "kitte": "きって", "matcha": "まっちゃ",
        "shinnyuu": "しんにゅう", "hon'ya": "ほんや", "honya": "ほにゃ", "kanji": "かんじ", "onna": "おんな",
        "toukyou": "とうきょう", "kak": "かk", "watashiha": "わたしは", "ra-men": "らーめn", "ra-menn": "らーめん",
        "xtsu": "っ", "fairu": "ふぁいる", "tyotto": "ちょっと", "n": "n", "kann": "かん", "sensei": "せんせい",
        "jisho": "じしょ", "dhi": "でぃ", "vaiorinn": "ゔぁいおりん", "gakkou": "がっこう",
    }
    bad = 0
    for raw, want in tests.items():
        got = to_kana(raw)
        if got != want:
            bad += 1
            print("FAIL", raw, got, want)
    for kana in ["きっ", "こんにちは", "きって", "まっちゃ", "しんにゅう", "ほんや", "がっこう", "ふぁいる", "らーめん", "ちょっと", "でぃ",
                 "ぢ", "っづ", "はなぢ", "っー", "ゔぁ", "っゃ", "んあ", "っ"]:
        back = to_kana(to_romaji(kana, typing=True))
        if back != kana:
            bad += 1
            print("ROUNDTRIP", kana, to_romaji(kana, typing=True), back)
    print(to_romaji("とうきょう"), to_romaji("ほんや"), to_romaji("きって"), to_romaji("まっちゃ"))
    print("romaji ok" if not bad else f"{bad} failures")
