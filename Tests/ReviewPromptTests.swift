import XCTest
@testable import Nihongo

/// When "How is Nihongo?" may be asked.
final class ReviewPromptTests: XCTestCase {
    private let appKeys = ["reviewAfterTryShown", "reviewAfterPurchaseShown", "reviewAskedAt", "reviewLikedVersion"]
    private let usageKeys = ["usageWords", "usageDays", "usageLastDay"]

    override func setUp() { clear() }
    override func tearDown() { clear() }

    private func clear() {
        appKeys.forEach(UserDefaults.standard.removeObject)
        usageKeys.forEach(GlossLanguage.defaults.removeObject)
    }

    private func days(_ n: Int, from date: Date) -> Date { date.addingTimeInterval(Double(n) * 86_400) }

    func testUsageNeedsRealUse() {
        XCTAssertFalse(AppPrompts.takeReview(.usage))
        GlossLanguage.defaults.set(AppPrompts.reviewWords, forKey: "usageWords")
        XCTAssertTrue(AppPrompts.takeReview(.usage))
    }

    func testDaysAloneAreEnough() {
        GlossLanguage.defaults.set(AppPrompts.reviewDays, forKey: "usageDays")
        XCTAssertTrue(AppPrompts.takeReview(.usage))
    }

    func testGapBetweenQuestions() {
        let now = Date()
        XCTAssertTrue(AppPrompts.takeReview(.tryIt, now: now))
        GlossLanguage.defaults.set(1_000, forKey: "usageWords")
        XCTAssertFalse(AppPrompts.takeReview(.usage, now: days(AppPrompts.reviewGapDays - 1, from: now)))
        XCTAssertTrue(AppPrompts.takeReview(.usage, now: days(AppPrompts.reviewGapDays, from: now)))
    }

    func testTryAndPurchaseAskOnce() {
        let now = Date()
        XCTAssertTrue(AppPrompts.takeReview(.tryIt, now: now))
        XCTAssertFalse(AppPrompts.takeReview(.tryIt, now: days(365, from: now)))
        XCTAssertTrue(AppPrompts.takeReview(.purchase, now: days(400, from: now)))
        XCTAssertFalse(AppPrompts.takeReview(.purchase, now: days(800, from: now)))
    }

    func testPurchaseHasShorterGap() {
        let now = Date()
        XCTAssertTrue(AppPrompts.takeReview(.tryIt, now: now))
        XCTAssertFalse(AppPrompts.takeReview(.purchase, now: days(AppPrompts.reviewGapAfterPurchaseDays - 1, from: now)))
        XCTAssertTrue(AppPrompts.takeReview(.purchase, now: days(AppPrompts.reviewGapAfterPurchaseDays, from: now)))
    }

    func testNotAgainAfterLikingThisVersion() {
        AppPrompts.noteLiked()
        XCTAssertFalse(AppPrompts.takeReview(.purchase, now: days(1_000, from: Date())))
    }
}
