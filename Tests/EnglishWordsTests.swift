import XCTest
@testable import Nihongo

/// English words and emoji on the candidate bar, and the sentence translate
/// mode replaces.
final class EnglishWordsTests: XCTestCase {
    func testSpellings() {
        XCTAssertEqual(EnglishWords.word(for: "pdf"), "PDF")
        XCTAssertEqual(EnglishWords.word(for: "app"), "App")
        XCTAssertEqual(EnglishWords.word(for: "wifi"), "WiFi")
        XCTAssertEqual(EnglishWords.word(for: "iphone"), "iPhone")
        XCTAssertEqual(EnglishWords.word(for: "typec"), "Type-C")
        XCTAssertEqual(EnglishWords.word(for: "ok"), "OK")
        XCTAssertNil(EnglishWords.word(for: "konnichiha"))
        XCTAssertNil(EnglishWords.word(for: "s"))
    }

    /// Romaji keeps the Japanese first; other letters put the English word first.
    func testRomajiOrNot() {
        for raw in ["ppt", "pdf", "kpi", "html", "kg"] {
            XCTAssertFalse(Romaji.isRomaji(raw), raw)
        }
        for raw in ["konnichiha", "ok", "bug", "wifi", "hon'ya", "ra-men", "kak"] {
            XCTAssertTrue(Romaji.isRomaji(raw), raw)
        }
    }

    func testEmoji() {
        XCTAssertEqual(EmojiSuggestions.emoji(for: "猫"), "🐱")
        XCTAssertEqual(EmojiSuggestions.emoji(for: "ねこ"), "🐱")
        XCTAssertNil(EmojiSuggestions.emoji(for: "日"))
    }

    func testSentenceAtCursor() {
        // A Latin "." ends a sentence, but not inside 3.5 or nihongo.app.
        XCTAssertEqual(Grammar.sentence(before: "Hi there. I like ca", after: "ts. Bye").text, "I like cats.")
        XCTAssertEqual(Grammar.sentence(before: "It costs 3.5 do", after: "llars").text, "It costs 3.5 dollars")
        // Just after a finished sentence: that sentence, its stop included.
        XCTAssertEqual(Grammar.sentence(before: "Hello. ", after: "").text, "Hello. ")
        XCTAssertEqual(Grammar.sentence(before: "昨日は寒かった。", after: "").text, "昨日は寒かった。")
        // Between two sentences, the one before is not joined to the one after.
        XCTAssertEqual(Grammar.sentence(before: "One. ", after: "Two.").text, "Two.")
    }
}
