import XCTest
@testable import Nihongo

/// Romaji to kana, as tools/romaji.py tests it.
final class RomajiTests: XCTestCase {
    func testConvertsLikeAppleKeyboards() {
        let cases = ["konnichiha": "こんにちは", "konnnichiha": "こんにちは", "kitte": "きって", "matcha": "まっちゃ",
                     "shinnyuu": "しんにゅう", "hon'ya": "ほんや", "honya": "ほにゃ", "kanji": "かんじ", "onna": "おんな",
                     "toukyou": "とうきょう", "kak": "かk", "ra-menn": "らーめん", "xtsu": "っ", "fairu": "ふぁいる",
                     "tyotto": "ちょっと", "n": "n", "kann": "かん", "jisho": "じしょ", "dhi": "でぃ", "gakkou": "がっこう"]
        for (raw, kana) in cases { XCTAssertEqual(Romaji.kana(raw), kana, raw) }
    }

    func testRoundTripsForTyping() {
        for kana in ["きっ", "こんにちは", "きって", "まっちゃ", "しんにゅう", "ほんや", "がっこう", "ふぁいる", "らーめん"] {
            XCTAssertEqual(Romaji.kana(Romaji.romaji(kana, typing: true)), kana, kana)
        }
        XCTAssertEqual(Romaji.romaji("とうきょう"), "toukyou")
        XCTAssertEqual(Romaji.romaji("まっちゃ"), "matcha")
    }

    func testLettersForKana() {
        XCTAssertEqual(Romaji.letters("watashiha", forKana: 3), 7)
        XCTAssertEqual(Romaji.letters("kitte", forKana: 2), 3)
        XCTAssertEqual(Romaji.katakana("らーめん"), "ラーメン")
    }

    func testComposerBacksOverWholeKana() {
        let composer = Composer()
        "kyakka".forEach { composer.type(String($0)) }
        XCTAssertEqual(composer.preedit, "きゃっか")
        composer.backspace()
        XCTAssertEqual(composer.preedit, "きゃっ")
        composer.backspace()
        XCTAssertEqual(composer.preedit, "きゃ")
        composer.backspace()
        XCTAssertEqual(composer.preedit, "き")
        composer.type("n")
        XCTAssertEqual(composer.reading, "きん")
    }

    func testFlickKanaRoundTrip() {
        // Every kana the flick pad and its ゛゜小 key can make, alone and after ん and っ.
        let kana = "あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんー"
            + "ぁぃぅぇぉがぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽゃゅょっゎゔ"
        for c in kana.map(String.init) {
            for text in [c, "ん" + c, "っ" + c, c + "あ", "か" + c + "ん"] {
                XCTAssertEqual(Romaji.kana(Romaji.romaji(text, typing: true)), text, text)
            }
        }
    }

    func testComposerTakesFlickedKana() {
        let composer = Composer()
        for kana in ["は", "な", "ち"] { composer.type(kana: kana) }
        XCTAssertEqual(composer.preedit, "はなち")
        composer.replaceLastKana(with: "ぢ")
        XCTAssertEqual(composer.reading, "はなぢ")
        composer.type(kana: "ん")
        XCTAssertEqual(composer.reading, "はなぢん")
        composer.backspace()
        XCTAssertEqual(composer.reading, "はなぢ")
        XCTAssertEqual(composer.lastKana, "ぢ")
    }
}
