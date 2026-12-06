import XCTest
@testable import Nihongo

/// The politeness check: what is kept of the model's answer, and what it is asked.
final class ToneTests: XCTestCase {
    func testModelVerdictIsFiltered() {
        let rude = ToneCheck.verdict(sentence: "うるさい", language: .english, level: .rude, suits: true,
                                     explanation: "Very rude.", politer: "少し静かにしていただけますか")
        XCTAssertFalse(rude.suits)
        XCTAssertEqual(rude.politer, "少し静かにしていただけますか")
        let fine = ToneCheck.verdict(sentence: "いらっしゃいませ", language: .vietnamese, level: .polite, suits: true,
                                     explanation: "Lịch sự.", politer: "いらっしゃいませ！")
        XCTAssertNil(fine.politer)
        let japanese = ToneCheck.verdict(sentence: "来い", language: .vietnamese, level: .blunt, suits: false,
                                         explanation: "命令形です", politer: "来い")
        XCTAssertEqual(japanese.explanation, "")
        XCTAssertNil(japanese.politer)
    }

    func testPromptNamesTheReader() {
        XCTAssertEqual(ToneCheck.prompt("こんにちは", .customer, .vietnamese), "Người nhận: một khách hàng\nCâu: こんにちは")
        XCTAssertNotEqual(ToneCheck.key("こんにちは", .friend, .english), ToneCheck.key("こんにちは", .senior, .english))
    }
}
