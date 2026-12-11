import Foundation
import Observation
import StoreKit

/// Subscriptions via StoreKit 2 ($9.99/mo, or $79.99/yr with a 7-day free trial).
/// Phase 2 adds the "Crumblebake Storefront" tier (crumblebake_storefront_monthly / _annual) in the same group.
///
/// In the simulator, purchases run against `Crumb/Crumb.storekit` (set on the Run scheme), so the
/// whole paywall can be tested with no App Store Connect or RevenueCat setup. Before TestFlight:
/// create the same product IDs in App Store Connect. RevenueCat watches these purchases
/// (`purchasesAreCompletedBy: .myApp`, see RevenueCatBridge) for revenue charts and webhooks;
/// this class stays the source of truth for whether the app is unlocked.
@MainActor
@Observable
final class SubscriptionStore {
    static let monthlyID = "crumblebake_monthly"
    static let annualID = "crumblebake_annual"
    static let productIDs: Set<String> = [monthlyID, annualID]

    enum Status: Equatable {
        case unknown
        /// Never subscribed: show the hard paywall.
        case none
        case active(productID: String, expires: Date?, willRenew: Bool, inTrial: Bool)
        /// Subscribed before, not now: app opens read-only so nobody's orders are held hostage.
        case lapsed
    }

    private(set) var status: Status
    private(set) var products: [Product] = []
    private(set) var isEligibleForTrial = true
    private(set) var lastError: String?
    private var updatesTask: Task<Void, Never>?

    var monthly: Product? { products.first { $0.id == Self.monthlyID } }
    var annual: Product? { products.first { $0.id == Self.annualID } }

    var isActive: Bool {
        if case .active = status { return true }
        return false
    }
    var isReadOnly: Bool { status == .lapsed }
    var needsPaywall: Bool { status == .none }

    init() {
        // Start from the last known state so the paywall doesn't flash while StoreKit answers.
        switch UserDefaults.standard.string(forKey: "subscription.lastStatus") {
        case "active": status = .active(productID: "", expires: nil, willRenew: true, inTrial: false)
        case "lapsed": status = .lapsed
        case "none": status = .none
        default: status = .unknown
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-skipPaywall") {
            status = .active(productID: "debug", expires: nil, willRenew: true, inTrial: false)
        }
        #endif
    }

    func start() async {
        updatesTask?.cancel()
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refreshStatus()
            }
        }
        await loadProducts()
        await refreshStatus()
    }

    func loadProducts() async {
        do {
            products = try await Product.products(for: Self.productIDs).sorted { $0.price > $1.price }
            if let group = products.first?.subscription?.subscriptionGroupID {
                isEligibleForTrial = await Product.SubscriptionInfo.isEligibleForIntroOffer(for: group)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func refreshStatus() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-skipPaywall") { return }
        #endif
        var active: Status?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.productIDs.contains(t.productID), t.revocationDate == nil else { continue }
            var willRenew = true
            var inTrial = false
            if let product = products.first(where: { $0.id == t.productID }),
               let statuses = try? await product.subscription?.status,
               let current = statuses.first(where: { status in
                   if case .verified(let tx) = status.transaction { return tx.originalID == t.originalID }
                   return false
               }) {
                if case .verified(let info) = current.renewalInfo { willRenew = info.willAutoRenew }
                inTrial = t.offerType == .introductory
            }
            active = .active(productID: t.productID, expires: t.expirationDate, willRenew: willRenew, inTrial: inTrial)
        }
        if let active {
            status = active
        } else {
            var hadBefore = false
            for await result in Transaction.all {
                if case .verified(let t) = result, Self.productIDs.contains(t.productID) { hadBefore = true; break }
            }
            status = hadBefore ? .lapsed : .none
        }
        let key: String
        switch status {
        case .active: key = "active"
        case .lapsed: key = "lapsed"
        case .none: key = "none"
        case .unknown: key = "unknown"
        }
        UserDefaults.standard.set(key, forKey: "subscription.lastStatus")
    }

    /// Returns true when the purchase went through.
    func purchase(_ product: Product) async -> Bool {
        lastError = nil
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    lastError = "Apple couldn’t verify that purchase."
                    return false
                }
                await transaction.finish()
                await RevenueCatBridge.record(result)
                await refreshStatus()
                Telemetry.track(.subscriptionStarted, ["product": product.id, "trial": transaction.offerType == .introductory])
                return true
            case .pending:
                lastError = "Your purchase is waiting for approval."
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func restore() async {
        lastError = nil
        do {
            try await AppStore.sync()
            await RevenueCatBridge.syncPurchases()
            await refreshStatus()
            Telemetry.track(.purchasesRestored, ["active": isActive])
            if !isActive { lastError = "No active subscription found for this Apple ID." }
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Display helpers

    /// "7 days free, then $9.99/month starting Dec 17. …" — the honest-billing line shown above the button.
    func termsText(for product: Product?, now: Date = .now) -> String {
        let price = product?.displayPrice ?? (product?.id == Self.annualID ? "$79.99" : "$9.99")
        let isAnnual = (product?.id ?? Self.annualID) == Self.annualID
        let per = isAnnual ? "a year" : "a month"
        let trialDays = product == nil ? (isAnnual ? 7 : nil) : trialLengthDays(product)
        let cancel = "Cancel anytime in your iPhone’s Settings app › your name › Subscriptions at least a day before it renews and you won’t be charged."
        if isEligibleForTrial, let trialDays, trialDays > 0 {
            let first = Calendar.current.date(byAdding: .day, value: trialDays, to: now) ?? now
            return "\(trialDays) days free, then \(price) \(per) starting \(first.formatted(date: .long, time: .omitted)). Renews automatically until you cancel. \(cancel)"
        }
        return "\(price) \(per), starting today. Renews automatically until you cancel. \(cancel)"
    }

    func trialLengthDays(_ product: Product?) -> Int? {
        guard let offer = product?.subscription?.introductoryOffer, offer.paymentMode == .freeTrial else {
            // Before prices load, assume the App Store setup: only the yearly plan has the free week.
            return product == nil ? 7 : nil
        }
        let p = offer.period
        switch p.unit {
        case .day: return p.value
        case .week: return p.value * 7
        case .month: return p.value * 30
        case .year: return p.value * 365
        @unknown default: return nil
        }
    }

    var renewalText: String {
        switch status {
        case .active(let productID, let expires, let willRenew, let inTrial):
            let plan = productID == Self.monthlyID ? "Monthly plan" : productID == Self.annualID ? "Yearly plan" : "Subscribed"
            guard let expires else { return plan }
            let date = expires.formatted(.dateTime.month(.abbreviated).day())
            if inTrial { return "Free trial · ends \(date)" }
            return willRenew ? "\(plan) · renews \(date)" : "\(plan) · ends \(date)"
        case .lapsed: return "Subscription ended · read-only"
        case .none, .unknown: return "Not subscribed"
        }
    }
}
