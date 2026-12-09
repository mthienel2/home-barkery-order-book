import SwiftUI

/// Mockup: project/AppPaywall.dc.html — "Bake more. Chase less."
/// Honest billing: trial length, first-charge date and how to cancel sit above the button.
/// Week 4 wires this to RevenueCat offerings; for now it shows the planned prices and lets you in.
struct PaywallView: View {
    var onContinue: () -> Void

    enum Plan: String, CaseIterable { case yearly, monthly }
    @State private var plan: Plan = .yearly

    private var firstCharge: Date { Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Pill(text: "Crumb Pro", style: .pink)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Bake more.\nChase less.")
                        .font(.nunito(40, .black, relativeTo: .largeTitle))
                        .lineSpacing(-4)
                    Text("Every order, price and payment in one calm place, so your kitchen time goes to baking.")
                        .font(.crumbBody)
                        .foregroundStyle(Sprinkles.muted)
                }

                saturdayCard
                beforeAfter
                plans

                Text(termsText)
                    .font(.crumbCaption)
                    .foregroundStyle(Sprinkles.muted)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Start my free week", action: onContinue)
                    .buttonStyle(PrimaryButtonStyle())

                HStack(spacing: 20) {
                    Button("Restore") {} // TODO(week 4): Purchases.shared.restorePurchases()
                    Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link("Privacy", destination: URL(string: "https://example.com/privacy")!) // TODO: real privacy policy URL
                }
                .font(.crumbLabelBold)
                .foregroundStyle(Sprinkles.link)
                .frame(maxWidth: .infinity)
                .frame(minHeight: Sprinkles.minTouch)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .crumbScreen()
    }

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
            planCard(.yearly, title: "Yearly", price: "$79.99", detail: "$6.67 a month", badge: "SAVE 33%")
            planCard(.monthly, title: "Monthly", price: "$9.99", detail: "billed monthly", badge: nil)
        }
    }

    private func planCard(_ p: Plan, title: String, price: String, detail: String, badge: String?) -> some View {
        let selected = plan == p
        return Button { plan = p } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title).font(.crumbBodyBold)
                    if let badge { Pill(text: badge, style: .mint) }
                }
                Text(price).font(.bigNumber(26))
                Text(detail).font(.crumbCaption).foregroundStyle(Sprinkles.muted)
            }
            .foregroundStyle(Sprinkles.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous).fill(Sprinkles.card))
            .overlay(RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous)
                .strokeBorder(selected ? Sprinkles.accent : Sprinkles.outline, lineWidth: selected ? 3 : 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var termsText: String {
        let date = firstCharge.formatted(date: .long, time: .omitted)
        let amount = plan == .yearly ? "$79.99 a year" : "$9.99 a month"
        return "7 days free, then \(amount) starting \(date). Renews automatically until you cancel. Cancel anytime in Settings › Apple ID › Subscriptions at least a day before it renews and you won’t be charged."
    }
}
