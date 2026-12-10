import SwiftUI
import StoreKit

/// Mockup: project/AppPaywall.dc.html — "Bake more. Chase less."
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
                    Pill(text: "Crumblebake Pro", style: .pink)
                    Spacer()
                    if canClose {
                        Button { close() } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .black)).foregroundStyle(Sprinkles.muted)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Close")
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Bake more.\nChase less.")
                        .font(.nunito(40, .black, relativeTo: .largeTitle))
                    Text("Every order, price and payment in one calm place, so your kitchen time goes to baking.")
                        .font(.crumbBody)
                        .foregroundStyle(Sprinkles.muted)
                }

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
                    Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link("Privacy", destination: URL(string: "https://example.com/privacy")!) // TODO: real privacy policy URL before submission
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
    }

    private var buttonTitle: String {
        store.isEligibleForTrial && store.trialLengthDays(selected) != nil ? "Start my free week" : "Subscribe"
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

    private var saturdayCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Saturday, sorted").font(.nunito(17, .black))
                Spacer()
                Text("Friday, 9:00 PM").font(.crumbCaption).foregroundStyle(Sprinkles.muted)
            }
            ForEach(["3 cakes confirmed for pickup", "Every deposit is in", "You know you earned $31 an hour"], id: \.self) { line in
                HStack(spacing: 10) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .black))
                        .foregroundStyle(Sprinkles.onMint)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Sprinkles.mint))
                    Text(line).font(.crumbBodyBold)
                }
            }
        }
        .crumbCard()
        .accessibilityElement(children: .combine)
    }

    private var beforeAfter: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach([
                ("Scrolling DMs for order details at midnight", "Every order, one tap away"),
                ("Guessing a price and hoping it covers butter", "A price that pays you for your time"),
                ("Texting people about deposits", "Reminders that do the chasing"),
            ], id: \.0) { pair in
                let before = pair.0
                let after = pair.1
                VStack(alignment: .leading, spacing: 2) {
                    Text(before).font(.crumbLabel).strikethrough().foregroundStyle(Sprinkles.muted)
                    Text(after).font(.crumbBodyBold)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Instead of \(before.lowercased()): \(after.lowercased())")
            }
        }
    }

    private var plans: some View {
        HStack(spacing: 12) {
            planCard(id: SubscriptionStore.annualID, title: "Yearly",
                     price: store.annual?.displayPrice ?? "$79.99",
                     detail: perMonth(store.annual) ?? "$6.67 a month",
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
