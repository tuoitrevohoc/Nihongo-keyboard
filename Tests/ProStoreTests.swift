import StoreKitTest
import XCTest
@testable import Nihongo

/// Buys through a local StoreKit session and checks what the keyboard would read.
/// Debug builds treat Pro as on, so these turn on the free-tier switch first.
@MainActor
final class ProStoreTests: XCTestCase {
    private var session: SKTestSession!
    private var store: ProStore!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "Nihongo")
        session.disableDialogs = true
        session.clearTransactions()
        NihongoPro.debugFreeTier = true
        NihongoPro.publish(until: nil)
        store = ProStore()
        await store.loadProducts()
    }

    override func tearDown() async throws {
        session.clearTransactions()
        NihongoPro.publish(until: nil)
        NihongoPro.debugFreeTier = false
    }

    func testFreeUntilBought() async {
        await store.refresh()
        XCTAssertFalse(store.isPro)
        XCTAssertFalse(NihongoPro.isActive)
        XCTAssertFalse(NaturalPhrasing.isAvailable)
        XCTAssertEqual(NaturalPhrasing.unavailableReason(.english), NihongoPro.lockedMessage(.english))
    }

    func testFreeTierGetsNoSentenceTranslation() async {
        let result = await withCheckedContinuation { continuation in
            SentenceTranslator.shared.translate("你好", to: .english, delay: 0) { continuation.resume(returning: $0) }
        }
        XCTAssertNil(result)
        XCTAssertNil(SentenceTranslator.shared.lastError)
    }

    /// Text with kana is Japanese already; anything else with letters, Chinese
    /// hanzi included, can be turned into Japanese.
    func testWrittenElsewhereCanBeTranslated() {
        XCTAssertTrue(SentenceTranslator.isWrittenElsewhere("See you tomorrow"))
        XCTAssertTrue(SentenceTranslator.isWrittenElsewhere("Hẹn gặp lại"))
        XCTAssertTrue(SentenceTranslator.isWrittenElsewhere("明天见！"))
        XCTAssertTrue(SentenceTranslator.isWrittenElsewhere("我们 ok"))
        XCTAssertFalse(SentenceTranslator.isWrittenElsewhere("また明日！"))
        XCTAssertFalse(SentenceTranslator.isWrittenElsewhere("コーヒー ok"))
        XCTAssertFalse(SentenceTranslator.isWrittenElsewhere("123 !"))
    }

    func testLicenseTextsAreBundled() throws {
        for license in AboutView.licenses {
            let url = try XCTUnwrap(Bundle.main.url(forResource: license.file, withExtension: nil), license.file)
            // Not a placeholder; Tatoeba's is a short attribution with a link to CC BY 2.0 FR.
            XCTAssertGreaterThan(try Data(contentsOf: url).count, 300, license.file)
        }
    }

    func testYearlyOffersSevenDaysFreeOnlyOnce() async throws {
        XCTAssertEqual(store.trialDays, 7)
        let product = try XCTUnwrap(store.products.first { $0.id == ProStore.yearly })
        await store.buy(product)
        XCTAssertNil(store.trialDays)
    }

    func testLoadsBothPlansYearlyFirst() {
        XCTAssertEqual(store.products.map(\.id), [ProStore.yearly, ProStore.lifetime])
    }

    func testLifetimeTurnsProOn() async throws {
        let product = try XCTUnwrap(store.products.first { $0.id == ProStore.lifetime })
        let bought = await store.buy(product)
        XCTAssertTrue(bought)
        XCTAssertTrue(store.isLifetime)
        XCTAssertTrue(NihongoPro.isActive)
    }

    func testYearlyTurnsProOnAndExpiryEndsIt() async throws {
        let product = try XCTUnwrap(store.products.first { $0.id == ProStore.yearly })
        let bought = await store.buy(product)
        XCTAssertTrue(bought)
        XCTAssertFalse(store.isLifetime)
        XCTAssertTrue(NihongoPro.isActive)
        XCTAssertTrue(NihongoPro.purchaseIsActive)
        NihongoPro.publish(until: Date().addingTimeInterval(-60))
        XCTAssertFalse(NihongoPro.purchaseIsActive)
        // Debug builds follow the Test Nihongo Pro switch, so turn it off to see
        // what a Release build shows once the plan has run out.
        NihongoPro.debugFreeTier = true
        XCTAssertFalse(NihongoPro.isActive)
        XCTAssertTrue(NihongoPro.hasLapsed)
    }
}
