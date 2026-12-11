import Foundation
import StoreKit
import RevenueCat

/// RevenueCat in "purchases completed by my app" mode: SubscriptionStore still buys and finishes
/// every purchase with StoreKit 2 (and the simulator still uses Crumb.storekit), and RevenueCat only
/// watches. That gives us revenue charts, trial-conversion numbers, refunds and webhooks without
/// putting a second system in charge of who can use the app.
///
/// Kept in its own file so StoreKit and RevenueCat names never meet in SubscriptionStore.
/// Off when REVENUECAT_API_KEY is empty, so builds without the key just skip it.
enum RevenueCatBridge {
    static func start() {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "RevenueCatAPIKey") as? String,
              key.hasPrefix("appl_") else { return }
        #if DEBUG
        Purchases.logLevel = .warn
        #endif
        Purchases.configure(
            with: Configuration.Builder(withAPIKey: key)
                .with(purchasesAreCompletedBy: .myApp, storeKitVersion: .storeKit2)
                .build()
        )
    }

    /// Same id as Supabase, Sentry and PostHog, so a RevenueCat customer lines up with the
    /// PostHog person (RevenueCat's PostHog integration matches on this id).
    static func identify(_ id: String) {
        guard Purchases.isConfigured else { return }
        Task { _ = try? await Purchases.shared.logIn(id) }
    }

    static func reset() {
        guard Purchases.isConfigured, !Purchases.shared.isAnonymous else { return }
        Task { _ = try? await Purchases.shared.logOut() }
    }

    /// Hands a finished StoreKit purchase to RevenueCat right away (otherwise it notices later).
    static func record(_ result: StoreKit.Product.PurchaseResult) async {
        guard Purchases.isConfigured else { return }
        _ = try? await Purchases.shared.recordPurchase(result)
    }

    /// After "Restore purchases".
    static func syncPurchases() async {
        guard Purchases.isConfigured else { return }
        _ = try? await Purchases.shared.syncPurchases()
    }
}
