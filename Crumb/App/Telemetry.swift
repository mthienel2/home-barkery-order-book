import Foundation
import Sentry
import PostHog

/// Crash reporting (Sentry) and product analytics (PostHog), behind one small wrapper.
/// Both are off when their keys are missing from Info.plist, so builds without keys just skip them.
/// Privacy: no customer names, phone numbers, prices of individual orders or photos are ever sent;
/// events carry counts and choices only. Users are identified by their anonymous Supabase id.
enum Telemetry {
    private static var analyticsOn = false

    static func start() {
        if let dsn = infoValue("SentryDSN") {
            SentrySDK.start { options in
                options.dsn = dsn
                options.sendDefaultPii = false          // no IP addresses
                options.tracesSampleRate = 0.2          // performance traces for 1 in 5 sessions
                options.enableAppHangTracking = true
                #if DEBUG
                options.environment = "debug"
                #else
                options.environment = "production"
                #endif
                // Session Replay stays off: screens show customers' names and phone numbers.
            }
        }

        if let key = infoValue("PostHogAPIKey") {
            let config = PostHogConfig(apiKey: key, host: infoValue("PostHogHost") ?? "https://us.i.posthog.com")
            config.captureApplicationLifecycleEvents = true
            config.captureScreenViews = false           // SwiftUI view names aren't meaningful; we send named events
            #if DEBUG
            config.debug = false
            #endif
            PostHogSDK.shared.setup(config)
            analyticsOn = true
        }

        RevenueCatBridge.start()
    }

    /// Ties crash reports and analytics to the (anonymous) account, never to an email.
    static func identify(userID: UUID, signedInWithApple: Bool) {
        let id = userID.uuidString.lowercased()
        SentrySDK.setUser(User(userId: id))
        RevenueCatBridge.identify(id)
        guard analyticsOn else { return }
        PostHogSDK.shared.identify(id, userProperties: ["signed_in_with_apple": signedInWithApple])
    }

    static func reset() {
        SentrySDK.setUser(nil)
        RevenueCatBridge.reset()
        if analyticsOn { PostHogSDK.shared.reset() }
    }

    static func track(_ event: Event, _ properties: [String: Any] = [:]) {
        guard analyticsOn else { return }
        PostHogSDK.shared.capture(event.rawValue, properties: properties)
    }

    /// Logs an error that was handled (so it doesn't crash) but is still worth knowing about.
    /// Sends in-app feedback to Sentry's User Feedback, which emails project members
    /// (and lists it under User Feedback in Sentry) with the app version and device attached.
    static func sendFeedback(_ message: String, replyTo: String?) {
        let footer = "\n\n— Crumblebake \(AppInfo.version) · \(AppInfo.deviceModel) · iOS \(AppInfo.osVersion)"
        SentrySDK.capture(feedback: SentryFeedback(
            message: message + footer,
            name: nil,
            email: replyTo,
            source: .custom,
            associatedEventId: nil,
            attachments: nil
        ))
    }

    static func record(_ error: Error, context: String) {
        SentrySDK.capture(error: error) { scope in
            scope.setTag(value: context, key: "context")
        }
    }

    private static func infoValue(_ key: String) -> String? {
        guard let v = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !v.trimmingCharacters(in: .whitespaces).isEmpty, !v.hasPrefix("$(") else { return nil }
        return v
    }

    /// Every event the app sends, in one place.
    enum Event: String {
        case onboardingStepViewed = "onboarding_step_viewed"
        case pricingRevealViewed = "pricing_reveal_viewed"
        case onboardingCompleted = "onboarding_completed"
        case paywallViewed = "paywall_viewed"
        case subscriptionStarted = "subscription_started"
        case purchasesRestored = "purchases_restored"
        case orderCreated = "order_created"
        case orderStatusChanged = "order_status_changed"
        case paymentRecorded = "payment_recorded"
        case paymentRequestOpened = "payment_request_opened"
        case paymentRequestSent = "payment_request_sent"
        case pdfShared = "pdf_shared"
        case recipeCreated = "recipe_created"
        case signedInWithApple = "signed_in_with_apple"
        case feedbackSent = "feedback_sent"
        case csvExported = "csv_exported"
    }
}
