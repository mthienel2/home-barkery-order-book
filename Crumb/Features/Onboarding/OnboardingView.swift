import SwiftUI
import SwiftData

/// Flow 3: first-run onboarding. Three short questions, then starter templates for their kind of
/// baking, then the paywall (spec: "no account creation before purchase").
struct OnboardingView: View {
    var onFinish: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(SubscriptionStore.self) private var subscriptions
    @Query private var bakeries: [Bakery]
    @Query private var rules: [CapacityRule]
    @Query private var templates: [ProductTemplate]

    enum Step: Int, CaseIterable { case bake, volume, payments, paywall }
    enum Volume: String, CaseIterable, Identifiable {
        case few = "1–5", some = "6–10", many = "11–20", lots = "20+"
        var id: String { rawValue }
        /// (per day, per week) starting limits; editable later in More › Capacity.
        var limits: (day: Int, week: Int) {
            switch self {
            case .few: (2, 6)
            case .some: (3, 10)
            case .many: (4, 20)
            case .lots: (6, 30)
            }
        }
    }

    @State private var step: Step = .bake
    @State private var bakeryName = ""
    @State private var bakeTypes: Set<Seed.BakeType> = []
    @State private var volume: Volume?
    @State private var payments: Set<PaymentMethod> = []

    var body: some View {
        if step == .paywall {
            PaywallView(canClose: false, onDone: finishPaywall)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                progress
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch step {
                        case .bake: bakeStep
                        case .volume: volumeStep
                        case .payments: paymentsStep
                        case .paywall: EmptyView()
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 560, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                Button(step == .payments ? "See my order book" : "Next", action: next)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canContinue)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
            }
            .crumbScreen()
        }
    }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                Capsule().fill(i <= step.rawValue ? Sprinkles.accent : Sprinkles.track).frame(height: 6)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .overlay(alignment: .leading) {
            if step != .bake {
                Button { withAnimation { step = Step(rawValue: step.rawValue - 1) ?? .bake } } label: {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .black)).foregroundStyle(Sprinkles.ink)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back")
                .offset(x: 4, y: 40)
            }
        }
    }

    private var canContinue: Bool {
        switch step {
        case .bake: !bakeTypes.isEmpty
        case .volume: volume != nil
        case .payments, .paywall: true
        }
    }

    // MARK: Steps

    private var bakeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Pill(text: "Welcome to Crumblebake", style: .pink).padding(.top, 24)
            Text("What do you bake?").font(.nunito(32, .black, relativeTo: .largeTitle))
            Text("Pick all that apply. We’ll set up starter products with typical costs you can change.")
                .font(.crumbBody).foregroundStyle(Sprinkles.muted)
            VStack(spacing: 10) {
                ForEach(Seed.BakeType.allCases) { type in
                    choiceRow(type.rawValue, selected: bakeTypes.contains(type)) {
                        if bakeTypes.contains(type) { bakeTypes.remove(type) } else { bakeTypes.insert(type) }
                    }
                }
            }
            FieldLabel(text: "Bakery name (optional)")
            CrumbTextField(placeholder: "Sweets by Sam", text: $bakeryName)
        }
    }

    private var volumeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("How many orders a week?").font(.nunito(32, .black, relativeTo: .largeTitle)).padding(.top, 24)
            Text("We’ll set daily and weekly limits so a Saturday never gets double-booked.")
                .font(.crumbBody).foregroundStyle(Sprinkles.muted)
            VStack(spacing: 10) {
                ForEach(Volume.allCases) { v in
                    choiceRow("\(v.rawValue) orders", detail: "Up to \(v.limits.day) a day, \(v.limits.week) a week", selected: volume == v) { volume = v }
                }
            }
        }
    }

    private var paymentsStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("How do customers pay you?").font(.nunito(32, .black, relativeTo: .largeTitle)).padding(.top, 24)
            Text("We’ll put your handles on quotes and invoices. You can add them in More › Business profile.")
                .font(.crumbBody).foregroundStyle(Sprinkles.muted)
            FlowLayout(spacing: 8) {
                ForEach(PaymentMethod.allCases.filter { $0 != .other }) { m in
                    ToggleChip(title: m.title, isOn: Binding(
                        get: { payments.contains(m) },
                        set: { if $0 { payments.insert(m) } else { payments.remove(m) } }
                    ))
                }
            }
        }
    }

    private func choiceRow(_ title: String, detail: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.crumbBodyBold)
                    if let detail { Text(detail).font(.crumbLabel).foregroundStyle(Sprinkles.muted) }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Sprinkles.accent : Sprinkles.outline)
            }
            .foregroundStyle(Sprinkles.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 60)
            .background(RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous).fill(Sprinkles.card))
            .overlay(RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous)
                .strokeBorder(selected ? Sprinkles.accent : Sprinkles.outline, lineWidth: selected ? 2.5 : 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Actions

    private func next() {
        if step == .payments { applyAnswers() }
        withAnimation { step = Step(rawValue: step.rawValue + 1) ?? .paywall }
        if step == .paywall && subscriptions.isActive { onFinish() }
    }

    private func applyAnswers() {
        guard let bakery = bakeries.first else { return }
        let name = bakeryName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { bakery.name = name }
        for m in payments where m != .cash && m != .card && bakery.paymentHandles[m.title] == nil {
            bakery.paymentHandles[m.title] = ""
        }
        UserDefaults.standard.set(PaymentMethod.allCases.filter(payments.contains).map(\.rawValue), forKey: "preferredPaymentMethods")
        bakery.updatedAt = .now
        bakery.needsSync = true

        if let volume {
            for (scope, limit) in [(CapacityScope.day, volume.limits.day), (.week, volume.limits.week)] {
                let rule = rules.first { $0.scope == scope } ?? {
                    let r = CapacityRule(scope: scope); context.insert(r); return r
                }()
                rule.limitOrders = limit
                rule.updatedAt = .now
                rule.needsSync = true
            }
        }
        if templates.isEmpty {
            for t in Seed.starterTemplates(for: Array(bakeTypes)) { context.insert(t) }
        }
        try? context.save()
    }

    private func finishPaywall() {
        onFinish()
    }
}

extension PaymentMethod {
    /// The baker's usual methods from onboarding, first one used as the default when recording a payment.
    static var preferred: [PaymentMethod] {
        (UserDefaults.standard.stringArray(forKey: "preferredPaymentMethods") ?? []).compactMap(PaymentMethod.init(rawValue:))
    }
}
