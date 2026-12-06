import StoreKit
import SwiftUI

/// The App Store side of Nihongo Pro. It asks StoreKit what is owned and hands the
/// answer to `NihongoPro`, which is what the keyboard reads.
@MainActor
final class ProStore: ObservableObject {
    static let shared = ProStore()
    static let yearly = "com.banhtieu.nihongo.pro.yearly"
    static let lifetime = "com.banhtieu.nihongo.pro.lifetime"
    /// The keyboard cannot see a renewal until the app opens, so a subscription
    /// counts for a while past its date.
    static let renewalGrace: TimeInterval = 7 * 24 * 3600

    @Published private(set) var products: [Product] = []
    @Published private(set) var isPro = NihongoPro.isActive
    @Published private(set) var isLifetime = false
    @Published private(set) var isSubscribed = false
    @Published private(set) var loadFailed = false
    /// Days of the yearly plan's free trial; nil when this person can't have one.
    @Published private(set) var trialDays: Int?
    @Published private(set) var busy = false
    @Published var message: String?

    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { [weak self] in
            await self?.refresh()
            await self?.loadProducts()
        }
    }

    func loadProducts() async {
        loadFailed = false
        do {
            let found = try await Product.products(for: [Self.yearly, Self.lifetime])
            products = found.sorted { $0.id == Self.yearly && $1.id != Self.yearly }
            loadFailed = found.isEmpty
            await refreshTrial()
        } catch {
            loadFailed = true
        }
    }

    private func refreshTrial() async {
        guard let subscription = products.first(where: { $0.id == Self.yearly })?.subscription,
              let offer = subscription.introductoryOffer, offer.paymentMode == .freeTrial,
              await subscription.isEligibleForIntroOffer else {
            trialDays = nil
            return
        }
        let days: Int
        switch offer.period.unit {
        case .day: days = 1
        case .week: days = 7
        case .month: days = 30
        case .year: days = 365
        @unknown default: days = 0
        }
        trialDays = days * offer.period.value * max(offer.periodCount, 1)
    }

    /// Reads what is owned and republishes it for the keyboard.
    func refresh() async {
        var until: Date?
        var lifetime = false
        var subscribed = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            if let expiry = transaction.expirationDate {
                let end = expiry.addingTimeInterval(Self.renewalGrace)
                until = max(until ?? end, end)
                subscribed = true
            } else {
                lifetime = true
                until = .distantFuture
            }
        }
        NihongoPro.publish(until: until)
        isLifetime = lifetime
        isSubscribed = subscribed
        await refreshTrial()
        isPro = NihongoPro.isActive
    }

    /// True when Pro is now on.
    @discardableResult
    func buy(_ product: Product) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    message = Loc("App Store không xác nhận được giao dịch.", "The App Store could not verify the purchase.")
                    return false
                }
                await transaction.finish()
                #if DEBUG
                NihongoPro.debugFreeTier = false
                #endif
                await refresh()
                return isPro
            case .pending:
                message = Loc("Giao dịch đang chờ duyệt. Pro sẽ bật khi được duyệt.",
                            "The purchase is waiting for approval. Pro turns on once it is approved.")
            case .userCancelled: break
            @unknown default: break
            }
        } catch {
            message = error.localizedDescription
        }
        return false
    }

    #if DEBUG
    /// Turns Pro on without the App Store, to walk through the upgrade.
    func simulatePurchase() async {
        NihongoPro.debugFreeTier = false
        await refresh()
    }
    #endif

    func restore() async {
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !isPro { message = Loc("Không tìm thấy gói Pro nào trên tài khoản này.", "No Pro purchase was found on this account.") }
        } catch StoreKitError.userCancelled {
        } catch {
            message = error.localizedDescription
        }
    }
}
