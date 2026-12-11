import SwiftUI
import StoreKit

/// Design: onboarding canvas, screen 12 — "Saturday, sorted."
/// Honest billing: trial length, first-charge date and how to cancel sit above the button.
/// No timers, no fake discounts. `canClose` is false for the hard paywall after onboarding.
struct PaywallView: View {
    var canClose: Bool = true
    var onDone: () -> Void

    @Environment(SubscriptionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID = SubscriptionStore.annualID
    @State private var isPurchasing = false

    private var selected: Product? { store.products.first { $0.id == selectedID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Pill(text: "Crumblebake", style: .pink)
                    Spacer()
                    if canClose {
                        Button { close() } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .black)).foregroundStyle(Sprinkles.muted)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Close")
                    }
                }
                Text("Saturday, sorted.")
                    .font(.nunito(32, .black, relativeTo: .largeTitle))
                    .accessibilityAddTraits(.isHeader)

                saturdayCard
                beforeAfter
                plans

                Text(store.termsText(for: selected))
                    .font(.crumbCaption)
                    .foregroundStyle(Sprinkles.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if let error = store.lastError {
                    Text(error).font(.crumbLabelBold).foregroundStyle(Sprinkles.dueFG)
                }

                Button(action: buy) {
                    if isPurchasing { ProgressView().tint(.white) } else { Text(buttonTitle) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isPurchasing || selected == nil)

                HStack(spacing: 20) {
                    Button("Restore") { Task { await restore() } }
                    Link("Terms", destination: Links.terms)
                    Link("Privacy", destination: Links.privacy)
                }
                .font(.crumbLabelBold)
                .foregroundStyle(Sprinkles.link)
                .frame(maxWidth: .infinity)
                .frame(minHeight: Sprinkles.minTouch)

                if store.products.isEmpty {
                    Text("Couldn’t load prices from the App Store. Check your connection and try again.")
                        .font(.crumbCaption).foregroundStyle(Sprinkles.muted)
                    Button("Try again") { Task { await store.loadProducts() } }
                        .font(.crumbLabelBold).foregroundStyle(Sprinkles.link)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .crumbScreen()
        .interactiveDismissDisabled(!canClose)
        .task { if store.products.isEmpty { await store.loadProducts() } }
        .onAppear { Telemetry.track(.paywallViewed, ["can_close": canClose, "personalized": PaywallPersonal.saved != nil]) }
    }

    private var buttonTitle: String {
        let trial = selected == nil ? selectedID == SubscriptionStore.annualID : store.trialLengthDays(selected) != nil
        return store.isEligibleForTrial && trial ? "Start my free week" : "Subscribe"
    }

    private func buy() {
        guard let selected else { return }
        isPurchasing = true
        Task {
            let ok = await store.purchase(selected)
            isPurchasing = false
            if ok { close() }
        }
    }

    private func restore() async {
        isPurchasing = true
        await store.restore()
        isPurchasing = false
        if store.isActive { close() }
    }

    private func close() {
        onDone()
        dismiss()
    }

    // MARK: Sections

    /// Answers from onboarding (their bake, price and wage); generic if they skipped it.
    private var personal: PaywallPersonal { PaywallPersonal.saved ?? .generic }

    /// The relief: their week, already handled.
    private var saturdayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Friday, 9:00 PM").font(.crumbLabelBold).foregroundStyle(Sprinkles.muted)
                Spacer()
                Text("Feet up").font(.crumbLabelBold).foregroundStyle(Sprinkles.accent)
            }
            CheckRow(title: "\(personal.confirmedTomorrow) \(personal.confirmedTomorrow == 1 ? "order" : "orders") confirmed for tomorrow",
                     detail: "Times, flavors and allergies in one list")
            CheckRow(title: "Every deposit is already in", detail: "Nobody chased, nothing awkward")
            CheckRow(title: "This week paid you \(personal.wageText)", detail: personal.priceLine)
        }
        .crumbCard()
    }

    private var beforeAfter: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach([
                (personal.beforeOrders, "Every order, one tap away"),
                (personal.beforePrice, "A price that pays you for your time"),
            ], id: \.0) { pair in
                let before = pair.0
                let after = pair.1
                VStack(alignment: .leading, spacing: 1) {
                    Text(before).font(.crumbLabel).strikethrough().foregroundStyle(Sprinkles.muted)
                    Text(after).font(.crumbBodyBold)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Instead of \(before.lowercased()): \(after.lowercased())")
            }
        }
        .padding(.horizontal, 4)
    }

    private var plans: some View {
        HStack(spacing: 12) {
            planCard(id: SubscriptionStore.annualID, title: "Yearly",
                     price: store.annual?.displayPrice ?? "$79.99",
                     detail: (perMonth(store.annual) ?? "$6.67 a month") + " · 1 week free",
                     badge: savingsBadge)
            planCard(id: SubscriptionStore.monthlyID, title: "Monthly",
                     price: store.monthly?.displayPrice ?? "$9.99",
                     detail: "billed monthly", badge: nil)
        }
    }

    private func perMonth(_ product: Product?) -> String? {
        guard let product else { return nil }
        let monthly = product.price / 12
        return monthly.formatted(product.priceFormatStyle) + " a month"
    }

    private var savingsBadge: String? {
        guard let a = store.annual?.price, let m = store.monthly?.price, m > 0 else { return "SAVE 33%" }
        let pct = NSDecimalNumber(decimal: (1 - a / (m * 12)) * 100).intValue
        return pct > 0 ? "SAVE \(pct)%" : nil
    }

    private func planCard(id: String, title: String, price: String, detail: String, badge: String?) -> some View {
        let isSelected = selectedID == id
        return Button { selectedID = id } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title).font(.crumbBodyBold)
                    if let badge { Pill(text: badge, style: .mint) }
                }
                Text(price).font(.bigNumber(26)).minimumScaleFactor(0.7).lineLimit(1)
                Text(detail).font(.crumbCaption).foregroundStyle(Sprinkles.muted)
            }
            .foregroundStyle(Sprinkles.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous).fill(Sprinkles.card))
            .overlay(RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous)
                .strokeBorder(isSelected ? Sprinkles.accent : Sprinkles.outline, lineWidth: isSelected ? 3 : 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
