import SwiftUI
import SwiftData

/// First-run onboarding (design: "Crumblebake onboarding" canvas). Twelve quick screens:
/// get to know the baker, price their favourite bake, reveal what they really earn, set up,
/// then the paywall. Every answer is used: products, capacity, payment apps, the paywall scene.
struct OnboardingView: View {
    var onFinish: () -> Void

    enum Step: Int, CaseIterable {
        case welcome, bake, tracking, pain, volume, goal, price, reveal, payments, reminders, ready, paywall
    }

    @Environment(\.modelContext) private var context
    @Environment(SubscriptionStore.self) private var subscriptions
    @State private var model = OnboardingModel()
    @State private var step: Step = .welcome
    @State private var applied = false
    @FocusState private var focused: Bool

    var body: some View {
        if step == .paywall {
            PaywallView(canClose: false, onDone: onFinish)
        } else {
            VStack(spacing: 0) {
                if (1...9).contains(step.rawValue) { topBar }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) { screen }
                        .padding(.horizontal, 24)
                        .padding(.top, step == .welcome ? 48 : 20)
                        .padding(.bottom, 24)
                        .frame(maxWidth: 560, alignment: .leading)
                        .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                footer
            }
            .crumbScreen()
            .animation(.snappy(duration: 0.25), value: step)
            .onAppear { Telemetry.track(.onboardingStepViewed, ["step": "\(step)", "index": step.rawValue]) }
            .onChange(of: step) { _, new in
                Telemetry.track(.onboardingStepViewed, ["step": "\(new)", "index": new.rawValue])
                if new == .reveal {
                    Telemetry.track(.pricingRevealViewed, [
                        "item": model.priceItem.rawValue,
                        "undercharging": model.isUndercharging,
                        "current_wage": NSDecimalNumber(decimal: model.currentWage ?? 0).doubleValue,
                        "suggested_wage": NSDecimalNumber(decimal: model.suggestedWage).doubleValue,
                        "hourly_rate": model.rateValue.rounded(),
                        "hands_on_hours": model.hours,
                    ])
                }
            }
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { go(-1) } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .black))
                    .foregroundStyle(Sprinkles.ink).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Back")
            HStack(spacing: 4) {
                ForEach(1...9, id: \.self) { i in
                    Capsule().fill(i <= step.rawValue ? Sprinkles.accent : Sprinkles.track).frame(height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue) of 9")
            if isSkippable {
                Button("Skip") { focused = false; go(1) }
                    .font(.nunito(14, .extraBold)).foregroundStyle(Sprinkles.muted)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .frame(maxWidth: 600)
    }

    private var isSkippable: Bool {
        switch step {
        case .bake, .tracking, .pain, .volume, .goal, .payments: return true
        default: return false
        }
    }

    @ViewBuilder private var footer: some View {
        VStack(spacing: 6) {
            switch step {
            case .welcome:
                Button("Let’s set it up") { focused = false; go(1) }.buttonStyle(PrimaryButtonStyle())
                Text("Takes about a minute").font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            case .price:
                if model.currentPrice == nil {
                    MissingHint("Enter what you charge now to see what you earn.")
                }
                Button("Show me what I earn") { focused = false; go(1) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.currentPrice == nil)
            case .reveal:
                if model.isUndercharging {
                    Button("Use \(OnboardingModel.money(model.suggestedPrice)) for this \(model.priceNoun)") {
                        model.useSuggestedPrice = true
                        go(1)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("Keep \(OnboardingModel.money(model.currentPrice ?? 0)) for now") {
                        model.useSuggestedPrice = false
                        go(1)
                    }
                    .font(.nunito(15, .extraBold)).foregroundStyle(Sprinkles.link).frame(minHeight: 44)
                } else {
                    Button("Next") { model.useSuggestedPrice = false; go(1) }.buttonStyle(PrimaryButtonStyle())
                }
            case .reminders:
                Button("Turn on reminders") {
                    Task {
                        await ReminderScheduler.requestAuthorization()
                        finishSetup()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Not now") { finishSetup() }
                    .font(.nunito(15, .extraBold)).foregroundStyle(Sprinkles.link).frame(minHeight: 44)
            case .ready:
                Button("See my order book") {
                    if subscriptions.isActive { onFinish() } else { step = .paywall }
                }
                .buttonStyle(PrimaryButtonStyle())
            default:
                Button("Next") { focused = false; go(1) }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Sprinkles.background)
    }

    private func go(_ delta: Int) {
        let next = max(0, min(Step.allCases.count - 1, step.rawValue + delta))
        step = Step(rawValue: next) ?? .welcome
    }

    private func finishSetup() {
        if !applied {
            model.apply(context: context)
            applied = true
            Telemetry.track(.onboardingCompleted, [
                "bake_types": model.bakeTypes.map(\.rawValue).sorted(),
                "tracking": model.tracking.map(\.rawValue).sorted(),
                "pains": model.pains.map(\.rawValue).sorted(),
                "volume": model.volume?.rawValue ?? "skipped",
                "goal": model.goal?.rawValue ?? "skipped",
                "used_suggested_price": model.useSuggestedPrice,
                "payment_apps": model.payments.map(\.rawValue).sorted(),
            ])
        }
        step = .ready
    }

    // MARK: Screens

    @ViewBuilder private var screen: some View {
        switch step {
        case .welcome: welcome
        case .bake: bake
        case .tracking: trackingScreen
        case .pain: pain
        case .volume: volumeScreen
        case .goal: goalScreen
        case .price: price
        case .reveal: reveal
        case .payments: paymentsScreen
        case .reminders: reminders
        case .ready: ready
        case .paywall: EmptyView()
        }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            Image("OnboardingCake")
                .resizable().scaledToFit()
                .frame(width: 200, height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
                .shadow(color: Sprinkles.cardShadow, radius: 0, y: 2)
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("Welcome to Crumblebake").font(.nunito(14, .extraBold)).foregroundStyle(Sprinkles.accent)
                Text("Bake more.\nChase less.").font(.nunito(36, .black, relativeTo: .largeTitle)).multilineTextAlignment(.center)
                Text("Every order, price and payment for your home bakery in one calm place. Let’s set it up for the way you bake.")
                    .font(.crumbBody).foregroundStyle(Sprinkles.muted).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(text: "What’s your bakery called?")
                CrumbTextField(placeholder: "Sweets by Sam", text: $model.bakeryName)
                    .textInputAutocapitalization(.words)
                    .focused($focused)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var bake: some View {
        VStack(alignment: .leading, spacing: 20) {
            OnbHeading(title: "What do you bake?", subtitle: "Pick all that apply. We’ll set up starter products with typical costs you can change.")
            VStack(spacing: 10) {
                ForEach(Seed.BakeType.allCases) { type in
                    OptionRow(title: type.rawValue, detail: type.examples, selected: model.bakeTypes.contains(type)) {
                        if model.bakeTypes.contains(type) { model.bakeTypes.remove(type) } else { model.bakeTypes.insert(type) }
                        let options = OnboardingModel.PriceItem.options(for: model.bakeTypes)
                        if !options.contains(model.priceItem), let first = options.first {
                            model.selectPriceItem(first)
                        }
                    }
                }
            }
        }
    }

    private var trackingScreen: some View {
        VStack(alignment: .leading, spacing: 16) {
            OnbHeading(title: "Where do your orders live right now?", subtitle: "Be honest, we won’t judge.")
            VStack(spacing: 10) {
                ForEach(OnboardingModel.Tracking.allCases) { t in
                    OptionRow(title: t.rawValue, selected: model.tracking.contains(t)) {
                        if model.tracking.contains(t) { model.tracking.remove(t) } else { model.tracking.insert(t) }
                    }
                }
            }
            if !model.tracking.isEmpty {
                Text("Crumblebake pulls \(trackingPhrase) into one tidy order list.")
                    .font(.nunito(14, .bold))
                    .foregroundStyle(Sprinkles.onMint)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Sprinkles.mint))
            }
        }
    }

    private var trackingPhrase: String {
        let messages = model.tracking.contains(.dms) || model.tracking.contains(.texts)
        let notes = model.tracking.contains(.notebook) || model.tracking.contains(.notes) || model.tracking.contains(.spreadsheet)
        switch (messages, notes) {
        case (true, true): return "those messages and notes"
        case (true, false): return "those DMs and texts"
        case (false, true): return "those notes"
        default: return "everything"
        }
    }

    private var pain: some View {
        VStack(alignment: .leading, spacing: 20) {
            OnbHeading(title: "What’s the hardest part right now?", subtitle: "Pick up to two. We’ll put those front and center.")
            VStack(spacing: 10) {
                ForEach(OnboardingModel.Pain.allCases) { p in
                    OptionRow(title: p.rawValue, detail: p.detail, selected: model.pains.contains(p)) { model.togglePain(p) }
                        .opacity(!model.pains.contains(p) && model.pains.count >= 2 ? 0.5 : 1)
                }
            }
        }
    }

    private var volumeScreen: some View {
        VStack(alignment: .leading, spacing: 20) {
            OnbHeading(title: "How many orders do you take in a week?", subtitle: "We’ll set limits so a Saturday never gets double-booked. You can change them anytime.")
            VStack(spacing: 10) {
                ForEach(OnboardingModel.Volume.allCases) { v in
                    OptionRow(title: v.rawValue, detail: "Up to \(v.limits.day) a day, \(v.limits.week) a week",
                              selected: model.volume == v, multi: false) { model.volume = v }
                }
            }
        }
    }

    private var goalScreen: some View {
        VStack(alignment: .leading, spacing: 20) {
            OnbHeading(title: "What do you want your baking to do for you?", subtitle: nil)
            VStack(spacing: 10) {
                ForEach(OnboardingModel.Goal.allCases) { g in
                    OptionRow(title: g.rawValue, selected: model.goal == g, multi: false) { model.goal = g }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(text: "Monthly goal (optional)")
                MoneyField(placeholder: "1,500", text: $model.monthlyGoalText).focused($focused)
            }
        }
    }

    private var price: some View {
        VStack(alignment: .leading, spacing: 16) {
            OnbHeading(title: "Let’s price your favorite bake", subtitle: "We filled in typical numbers. Nudge them if you know yours.")
            FlowLayout(spacing: 8) {
                ForEach(OnboardingModel.PriceItem.options(for: model.bakeTypes)) { item in
                    Chip(title: item.rawValue, isSelected: model.priceItem == item) { model.selectPriceItem(item) }
                }
            }
            if model.priceItem == .custom {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(text: "What is it?")
                    CrumbTextField(placeholder: "e.g. Cake pops, cheesecake, empanadas", text: $model.customBakeName)
                        .focused($focused)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(text: "What do you charge for it now?")
                MoneyField(placeholder: "65", text: $model.currentPriceText, large: true).focused($focused)
            }
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    OnbSlider(label: "Your hands-on time", valueText: "\(model.hours.formatted(.number.precision(.fractionLength(0...2)))) h",
                              value: $model.hours, range: 0.25...8, step: 0.25)
                    Text("Only the time you’re working, not rising, baking or cooling. Baking a batch? Divide by how many you make.")
                        .font(.crumbCaption).foregroundStyle(Sprinkles.muted)
                }
                OnbSlider(label: "Ingredients & packaging", valueText: Money.format(Decimal(model.materials)),
                          value: $model.materials, range: 1...60, step: 1)
                VStack(alignment: .leading, spacing: 6) {
                    OnbSlider(label: "What your time is worth", valueText: Money.format(model.hourlyRate) + "/hr",
                              value: $model.rateValue, range: 15...60, step: 1)
                    Text("Your price pays you this, plus 20% profit on top. Change it anytime in Pricing.")
                        .font(.crumbCaption).foregroundStyle(Sprinkles.muted)
                }
            }
            .crumbCard(padding: 16)
        }
    }

    @ViewBuilder private var reveal: some View {
        let current = model.currentPrice ?? 0
        let currentWage = model.currentWage ?? 0
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("At \(OnboardingModel.money(current)), after costs, you’re earning")
                    .font(.nunito(15, .bold)).foregroundStyle(Sprinkles.muted)
                if currentWage <= 0 {
                    Text("Nothing").font(.bigNumber(48))
                    Text("Your costs eat the whole price.").font(.crumbLabelBold).foregroundStyle(Sprinkles.dueFG)
                } else {
                    Text(OnboardingModel.wage(currentWage)).font(.bigNumber(48))
                }
            }
            .crumbCard(padding: 20)
            .accessibilityElement(children: .combine)

            if model.isUndercharging {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Crumblebake suggests").font(.nunito(15, .extraBold))
                    Text(OnboardingModel.money(model.suggestedPrice)).font(.bigNumber(48))
                    Text(model.suggestedProfit > 0
                         ? "which pays your \(OnboardingModel.wage(model.suggestedWage)), plus \(OnboardingModel.money(PricingEngine.round(model.suggestedProfit, scale: 0))) profit"
                         : "which pays you \(OnboardingModel.wage(model.suggestedWage))").font(.nunito(16, .extraBold))
                }
                .foregroundStyle(Sprinkles.onMint)
                .crumbCard(padding: 20, fill: Sprinkles.mint, shadow: false)
                .accessibilityElement(children: .combine)

                WageBar(label: "Now", value: OnboardingModel.wage(currentWage),
                        fraction: barFraction(currentWage), color: Sprinkles.outline)
                WageBar(label: "With Crumblebake", value: OnboardingModel.wage(model.suggestedWage),
                        fraction: barFraction(model.suggestedWage), color: Sprinkles.accent)

                if model.extraPerMonth > 0 {
                    Text(extraLine).font(.nunito(15, .bold)).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("You’re already charging enough to pay yourself \(OnboardingModel.wage(model.suggestedWage)) or more. Nice. Crumblebake will keep it that way as your costs change.")
                    .font(.nunito(16, .bold))
                    .foregroundStyle(Sprinkles.onMint)
                    .crumbCard(padding: 20, fill: Sprinkles.mint, shadow: false)
            }

            Text(breakdownLine).font(.crumbCaption).foregroundStyle(Sprinkles.muted)
        }
    }

    private var breakdownLine: String {
        let hours = model.hours.formatted(.number.precision(.fractionLength(0...2)))
        let margin = NSDecimalNumber(decimal: model.marginPct * 100).intValue
        return "\(OnboardingModel.money(Decimal(model.materials))) ingredients + \(OnboardingModel.money(model.overhead)) overhead + \(hours) h at \(OnboardingModel.money(model.hourlyRate))/hr, +\(margin)% profit, rounded to \(OnboardingModel.money(model.roundingStep)). Change these anytime in Pricing."
    }

    private var extraLine: AttributedString {
        let n = (model.volume ?? .some).exampleOrdersPerWeek
        var s = AttributedString("If \(n == 1 ? "one" : "two") of your weekly orders were this \(model.priceNoun), that’s about ")
        var amount = AttributedString("\(OnboardingModel.money(model.extraPerMonth)) more a month")
        amount.foregroundColor = Sprinkles.accent
        amount.font = .nunito(15, .black)
        s += amount
        if let goal = model.monthlyGoal {
            let share = NSDecimalNumber(decimal: model.extraPerMonth / goal).doubleValue
            let phrase: String
            if share >= 1 { phrase = "more than your whole" }
            else if share >= 0.5 { phrase = "over half of your" }
            else if share >= 1.0 / 3 { phrase = "over a third of your" }
            else if share >= 0.25 { phrase = "a quarter of your" }
            else { phrase = "a real start on your" }
            s += AttributedString(", \(phrase) \(OnboardingModel.money(goal)) goal.")
        } else {
            s += AttributedString(".")
        }
        return s
    }

    private func barFraction(_ wage: Decimal) -> Double {
        let top = max(NSDecimalNumber(decimal: model.suggestedWage).doubleValue, 1) / 0.72
        return min(1, max(0.04, NSDecimalNumber(decimal: wage).doubleValue / top))
    }

    private var paymentsScreen: some View {
        VStack(alignment: .leading, spacing: 16) {
            OnbHeading(title: "How do customers pay you?", subtitle: "Your handles go on every quote and invoice, so nobody has to ask.")
            FlowLayout(spacing: 8) {
                ForEach(PaymentMethod.allCases.filter { $0 != .other }) { m in
                    ToggleChip(title: m.title, isOn: Binding(
                        get: { model.payments.contains(m) },
                        set: { if $0 { model.payments.insert(m) } else { model.payments.remove(m) } }
                    ))
                }
            }
            ForEach([PaymentMethod.venmo, .cashApp, .zelle].filter { model.payments.contains($0) }) { m in
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(text: "Your \(m.title)")
                    CrumbTextField(placeholder: placeholder(for: m), text: Binding(
                        get: { model.handles[m] ?? "" },
                        set: { model.handles[m] = $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                }
            }
            if !model.payments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ON YOUR QUOTES").font(.nunito(12, .extraBold)).foregroundStyle(Sprinkles.muted)
                    Text("Deposit to confirm: \(Money.format(DepositCalculator.deposit(total: model.chosenPrice, pct: 0.5), cents: true))")
                        .font(.crumbBodyBold)
                    Text(quotePayLine).font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                }
                .crumbCard()
            }
        }
    }

    private func placeholder(for m: PaymentMethod) -> String {
        switch m {
        case .venmo: return "@your-venmo"
        case .cashApp: return "$yourcashtag"
        default: return "Phone or email"
        }
    }

    private var quotePayLine: String {
        let parts = PaymentMethod.allCases.filter { model.payments.contains($0) }.map { m -> String in
            let h = (model.handles[m] ?? "").trimmingCharacters(in: .whitespaces)
            return h.isEmpty ? m.title : "\(m.title) \(h)"
        }
        return "Pay with " + parts.joined(separator: ", ")
    }

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 14) {
            OnbHeading(title: "Let Crumblebake do the chasing", subtitle: "We’ll nudge you, never your customers. You decide what to send.")
            ReminderPreview(title: "Balance due",
                            message: "Maya R. owes \(Money.format(DepositCalculator.deposit(total: model.chosenPrice, pct: 0.5))) for Saturday’s \(model.priceNoun).",
                            when: "Wed 9:00")
            ReminderPreview(title: "Pickup tomorrow", message: "Jordan K. · Dozen sugar cookies at 3:30 PM.", when: "Fri 6:00")
            ReminderPreview(title: "Deposit not in yet", message: "Sam W. hasn’t paid the $120 deposit for Saturday’s \(model.priceNoun).", when: "Thu 9:00")
            Text("Next, iPhone will ask to allow notifications. You can turn them off in Settings anytime.")
                .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
        }
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: 20) {
            OnbHeading(title: "\(readyName) is ready", subtitle: "Here’s what we set up from your answers.")
            VStack(alignment: .leading, spacing: 16) {
                ForEach(readyRows, id: \.title) { row in
                    CheckRow(title: row.title, detail: row.detail)
                }
            }
            .crumbCard(padding: 20)
        }
        .padding(.top, 24)
    }

    private var readyName: String {
        let n = model.bakeryName.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "Your bakery" : n
    }

    private struct ReadyRow { let title: String; let detail: String }

    private var readyRows: [ReadyRow] {
        var rows: [ReadyRow] = []
        let names = Seed.BakeType.allCases.filter { model.bakeTypes.contains($0) }.map(\.shortName)
        if !names.isEmpty {
            rows.append(ReadyRow(title: "\(ListFormatter.localizedString(byJoining: names).capitalizedFirst) on your menu",
                                 detail: "Starter products you can edit in Pricing"))
        }
        let wage = OnboardingModel.wage(model.chosenWage)
        if model.useSuggestedPrice, model.isUndercharging, let cur = model.currentPrice, let curWage = model.currentWage {
            let before = curWage > 0 ? OnboardingModel.wage(curWage) : "nothing"
            rows.append(ReadyRow(title: "\(model.priceItemTitle) priced at \(OnboardingModel.money(model.suggestedPrice))",
                                 detail: "Pays you \(wage), up from \(before) at \(OnboardingModel.money(cur))"))
        } else {
            rows.append(ReadyRow(title: "\(model.priceItemTitle) costed", detail: "Your real hours and costs, ready to quote"))
        }
        let limits = (model.volume ?? .some).limits
        rows.append(ReadyRow(title: "Up to \(limits.day) orders a day, \(limits.week) a week", detail: "Crumblebake warns you before you overbook"))
        rows.append(ReadyRow(title: "Deposit and pickup reminders", detail: "Balances flagged 3 days before pickup"))
        let apps = PaymentMethod.allCases.filter { model.payments.contains($0) }.map(\.title)
        if !apps.isEmpty {
            rows.append(ReadyRow(title: "Quotes show \(ListFormatter.localizedString(byJoining: apps))", detail: "Shared as a clean PDF"))
        }
        return rows
    }
}

// MARK: - Pieces

private struct OnbHeading: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.nunito(30, .black, relativeTo: .largeTitle))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.crumbBody)
                    .foregroundStyle(Sprinkles.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A big tappable answer row (checkbox for multi-select, radio for single).
struct OptionRow: View {
    let title: String
    var detail: String? = nil
    let selected: Bool
    var multi = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.nunito(16, .extraBold))
                    if let detail {
                        Text(detail).font(.nunito(13, .semibold)).foregroundStyle(Sprinkles.muted)
                    }
                }
                Spacer(minLength: 8)
                ZStack {
                    RoundedRectangle(cornerRadius: multi ? 8 : 13, style: .continuous)
                        .fill(selected ? Sprinkles.accent : Color.clear)
                    RoundedRectangle(cornerRadius: multi ? 8 : 13, style: .continuous)
                        .strokeBorder(selected ? Color.clear : Sprinkles.outline, lineWidth: 2)
                    if selected {
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .black)).foregroundStyle(.white)
                    }
                }
                .frame(width: 26, height: 26)
            }
            .foregroundStyle(Sprinkles.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Sprinkles.card))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(selected ? Sprinkles.accent : Sprinkles.outline, lineWidth: selected ? 2.5 : 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct MoneyField: View {
    let placeholder: String
    @Binding var text: String
    var large = false

    var body: some View {
        HStack(spacing: 4) {
            Text("$").font(.nunito(large ? 28 : 16, .black)).foregroundStyle(Sprinkles.muted)
            TextField(placeholder, text: $text)
                .keyboardType(.decimalPad)
                .font(.nunito(large ? 28 : 16, large ? .black : .bold))
        }
        .padding(.horizontal, 16)
        .frame(minHeight: large ? 60 : 48)
        .background(RoundedRectangle(cornerRadius: Sprinkles.inputRadius, style: .continuous).fill(Sprinkles.card))
        .overlay(RoundedRectangle(cornerRadius: Sprinkles.inputRadius, style: .continuous).strokeBorder(Sprinkles.outline, lineWidth: 1.5))
    }
}

private struct OnbSlider: View {
    let label: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.nunito(15, .extraBold))
                Spacer()
                Text(valueText).font(.nunito(20, .black))
            }
            Slider(value: $value, in: range, step: step)
                .tint(Sprinkles.accent)
                .accessibilityLabel(label)
                .accessibilityValue(valueText)
        }
    }
}

private struct WageBar: View {
    let label: String
    let value: String
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                Spacer()
                Text(value)
            }
            .font(.nunito(14, .extraBold))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Sprinkles.track)
                    Capsule().fill(color).frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 14)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ReminderPreview: View {
    let title: String
    let message: String
    let when: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Sprinkles.accent)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Sprinkles.softPink))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.nunito(15, .black))
                    Spacer()
                    Text(when).font(.crumbCaption).foregroundStyle(Sprinkles.muted)
                }
                Text(message).font(.nunito(14)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .crumbCard(vertical: 14, horizontal: 16)
        .accessibilityElement(children: .combine)
    }
}

/// Mint check + title + detail, used on the ready screen and the paywall.
struct CheckRow: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(Sprinkles.onMint)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Sprinkles.mint))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.nunito(16, .extraBold)).fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.crumbLabel).foregroundStyle(Sprinkles.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension Seed.BakeType {
    var examples: String {
        switch self {
        case .cakes: return "Birthdays, weddings, smash cakes"
        case .cookies: return "Sugar cookies, sets, favors"
        case .cupcakes: return "Dozens, boxes, platters"
        case .bread: return "Loaves, focaccia, bagels"
        case .pies: return "Fruit pies, cream pies, tarts, quiche"
        case .pastries: return "Cinnamon rolls, croissants, scones"
        case .treats: return "Brownies, macarons, cake pops, bars"
        case .other: return "Cheesecakes, donuts, anything else"
        }
    }

    var shortName: String {
        switch self {
        case .cakes: return "cakes"
        case .cookies: return "cookies"
        case .cupcakes: return "cupcakes"
        case .bread: return "bread"
        case .pies: return "pies"
        case .pastries: return "pastries"
        case .treats: return "treats"
        case .other: return "your own bakes"
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
