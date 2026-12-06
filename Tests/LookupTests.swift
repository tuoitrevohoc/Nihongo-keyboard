import XCTest
@testable import Nihongo

/// Lookups against the bundled Nihongo.sqlite: meanings, written text taken
/// back to dictionary words, readings, JLPT data and the app's search.
final class LookupTests: XCTestCase {
    private var dictionary: NihongoDictionary { .shared }

    override func setUpWithError() throws {
        try XCTSkipUnless(NihongoDictionary.shared.isAvailable)
    }

    func testMeanings() throws {
        let entry = try XCTUnwrap(dictionary.entry("食べる"))
        XCTAssertEqual(entry.firstReading, "たべる")
        XCTAssertEqual(entry.brief(.english), "to eat")
        XCTAssertNotNil(entry.meaning(.german))
        // Languages JMdict lacks show the English.
        XCTAssertEqual(entry.brief(.vietnamese), entry.brief(.english))
    }

    func testSegmentsIntoDictionaryWords() {
        let entries = dictionary.segment("昨日、ご飯を食べました")
        XCTAssertTrue(entries.contains { $0.word == "食べる" && $0.surface == "食べました" })
        XCTAssertEqual(dictionary.reading("食べました"), "たべました")
        XCTAssertEqual(Deinflector.bases("高かった").first { dictionary.entry($0.word) != nil }?.word, "高い")
    }

    func testStudyData() throws {
        let word = try XCTUnwrap(dictionary.jlpt("会う"))
        XCTAssertEqual(word.level, 5)
        XCTAssertEqual(word.reading, "あう")
        let kanji = try XCTUnwrap(dictionary.kanji("学"))
        XCTAssertTrue(kanji.onyomi.contains("ガク"))
    }

    func testSearch() {
        XCTAssertTrue(dictionary.words(search: "taberu").contains("食べる"))
        XCTAssertTrue(dictionary.words(search: "たべる").contains("食べる"))
        XCTAssertTrue(dictionary.words(search: "123").isEmpty)
    }

    func testPredictsTheNextWord() {
        XCTAssertFalse(dictionary.predictions(after: "私は").isEmpty)
    }
}
