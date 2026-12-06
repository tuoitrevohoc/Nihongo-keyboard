import XCTest
@testable import Nihongo

/// The kana-to-kanji search and learning from picks against the bundled
/// Nihongo.sqlite (the same as tools/engine.py, measured by tools/test_conversion.py).
final class ConversionTests: XCTestCase {
    private var folder: URL!
    private var saved: LearnedWords!

    override func setUpWithError() throws {
        try XCTSkipUnless(NihongoDictionary.shared.isAvailable)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        saved = NihongoDictionary.shared.learned
        NihongoDictionary.shared.learned = LearnedWords(directory: folder)
    }

    override func tearDownWithError() throws {
        if let saved { NihongoDictionary.shared.learned = saved }
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func first(_ reading: String) -> String? { NihongoDictionary.shared.candidates(reading).first?.text }

    func testConvertsWholeSentences() {
        XCTAssertEqual(first("わたしはがくせいです"), "私は学生です")
        XCTAssertEqual(first("きょうはいいてんきですね"), "今日はいい天気ですね")
        XCTAssertEqual(first("にほんごをべんきょうしています"), "日本語を勉強しています")
        XCTAssertEqual(first("とうきょうにいきたい"), "東京に行きたい")
    }

    func testOffersHomophonesKanaAndWordsOverTheStart() {
        let texts = NihongoDictionary.shared.candidates("かんじ").map(\.text)
        XCTAssertEqual(texts.first, "感じ")
        XCTAssertTrue(texts.prefix(6).contains("漢字"))
        XCTAssertTrue(texts.contains("かんじ"))
        XCTAssertTrue(texts.contains("カンジ"))
        let start = NihongoDictionary.shared.candidates("わたしはがくせいです").first { $0.consumed < 10 }
        XCTAssertEqual(start?.text, "私")
        XCTAssertEqual(start?.consumed, 3)
    }

    func testOnePickComesFirst() throws {
        try XCTSkipUnless(LearnedWords.isEnabled)
        NihongoDictionary.shared.learn(["漢字"])
        XCTAssertEqual(first("かんじ"), "漢字")
        XCTAssertEqual(first("わたしはがくせいです"), "私は学生です")
    }

    func testForgets() throws {
        try XCTSkipUnless(LearnedWords.isEnabled)
        NihongoDictionary.shared.learn(["漢字"])
        NihongoDictionary.shared.learned.forget()
        NihongoDictionary.shared.learned = NihongoDictionary.shared.learned
        XCTAssertEqual(first("かんじ"), "感じ")
    }

    func testKeepsPicksOnDisk() throws {
        try XCTSkipUnless(LearnedWords.isEnabled)
        NihongoDictionary.shared.learned.record([(previous: "私", word: "は")])
        NihongoDictionary.shared.learned.flush()
        XCTAssertEqual(LearnedWords(directory: folder).after("私")?["は"], 1)
    }

    func testFindsOneKeySlips() throws {
        let slip = try XCTUnwrap(NihongoDictionary.shared.slip(letters: "watashihagakudeidesu"))
        XCTAssertEqual(slip.corrected, "私は学生です")
        XCTAssertEqual(slip.typed, "で")
        XCTAssertEqual(slip.meant, "せ")
        XCTAssertNil(NihongoDictionary.shared.slip(letters: "watashihagakuseidesu"))
        XCTAssertNil(NihongoDictionary.shared.slip(letters: "toukyouniikitai"))
    }
}
