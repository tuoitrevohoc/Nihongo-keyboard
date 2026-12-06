import XCTest
@testable import Nihongo

/// grammar.json is written by tools/make_grammar.py and tested in Python
/// (tools/test_grammar.py); these check that ICU (NSRegularExpression) reads
/// every rule the same way, fixes included.
final class GrammarTests: XCTestCase {
    func testEveryRuleCompilesInICU() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "grammar", withExtension: "json")
            ?? Bundle.main.builtInPlugInsURL.flatMap { Bundle(url: $0.appendingPathComponent("NihongoKeyboard.appex")) }?
                .url(forResource: "grammar", withExtension: "json"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        for kind in ["issues", "patterns"] {
            for rule in try XCTUnwrap(json[kind] as? [[String: Any]]) {
                let pattern = try XCTUnwrap(rule["regex"] as? String)
                XCTAssertNoThrow(try NSRegularExpression(pattern: pattern), "\(rule["id"] ?? "?")")
            }
        }
    }

    private func fixes(_ sentence: String) -> [String: String] {
        Dictionary(Grammar.shared.review(sentence, language: .vietnamese).filter { $0.kind == .issue }
            .map { ($0.id, $0.fix ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    func testFixesFromData() {
        XCTAssertEqual(fixes("大きいな家に住んでいます")["i-adj-na"], "大きい")
        XCTAssertEqual(fixes("旅行は楽しいでした")["i-adj-deshita"], "楽しかったです")
        XCTAssertEqual(fixes("天気がいいかった")["ii-past"], "よかった")
        XCTAssertEqual(fixes("猫を好きです")["ga-suki"], "が好きです")
        XCTAssertEqual(fixes("図書館に勉強します")["de-action"], "図書館で勉強します")
        XCTAssertEqual(fixes("手紙を書きてください")["te-form"], "書いて")
        XCTAssertEqual(fixes("静かの町です")["na-adj-no"], "静かな")
    }

    func testCounterWords() {
        XCTAssertEqual(fixes("三個の本を買った")["counter"], "三冊の本")
        XCTAssertEqual(fixes("二本の猫")["counter"], "二匹の猫")
        for sentence in ["三冊の本を買った", "一つの家", "一杯の牛乳"] {
            XCTAssertNil(fixes(sentence)["counter"], sentence)
        }
    }

    func testRightSentencesStayClean() {
        for sentence in ["大きい家に住んでいます。", "静かな部屋です。", "猫がいます。", "明日行きます。", "日本語が分かります。",
                         "テニスができます。", "できるだけ早く来てください。", "彼女を好きになった。", "赤いのが好きです。"] {
            XCTAssertTrue(fixes(sentence).isEmpty, sentence)
        }
    }

    func testGrammarPointsAreFound() {
        let ids = Set(Grammar.shared.review("日本に行きたいので、毎日勉強しています。", language: .english).map(\.id))
        XCTAssertTrue(ids.isSuperset(of: ["tai", "node", "teiru"]))
    }

    func testNaturalNoteSaysWhatChanged() {
        let split = { NihongoDictionary.shared.words(in: $0) }
        XCTAssertEqual(NaturalPhrasing.changes(from: "猫を好きです", to: "猫が好きです", language: .english), "を → が")
        XCTAssertNil(NaturalPhrasing.changes(from: "今日はいい天気", to: "今日はいい天気。", language: .english, split: split))
        XCTAssertTrue(NaturalPhrasing.sameWords("今日は いい天気", "今日はいい天気！"))
    }

    func testModelFixesAreKeptSmall() {
        XCTAssertTrue(GrammarCheck.isLikelier("猫が好きです", than: "猫を好きです", cost: { _ in nil }))
        XCTAssertFalse(GrammarCheck.isLikelier("7時に起きる", than: "七時に起きる", cost: { _ in nil }))
        XCTAssertTrue(GrammarCheck.losesMeaningWord("私は行きます", from: "私も行きます"))
        XCTAssertFalse(GrammarCheck.losesMeaningWord("猫が好きです", from: "猫を好きです"))
    }
}
