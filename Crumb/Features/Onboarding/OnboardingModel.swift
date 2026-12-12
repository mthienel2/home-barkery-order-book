import Foundation
import Observation
import SwiftData

/// Everything the baker tells us during onboarding, plus the pricing reveal maths.
/// Design: the "Crumblebake onboarding" canvas (12 screens).
@MainActor
@Observable
final class OnboardingModel {
    // MARK: Answer types

    enum Tracking: String, CaseIterable, Identifiable {
        case dms = "Instagram & Facebook DMs", texts = "Text messages", notebook = "A paper notebook",
             notes = "The Notes app", spreadsheet = "A spreadsheet", head = "Honestly? In my head"
        var id: String { rawValue }
        /// Short phrase for the paywall's "before" line.
        var phrase: String {
            switch self {
            case .dms: "DMs"
            case .texts: "texts"
            case .notebook: "a notebook"
            case .notes: "the Notes app"
            case .spreadsheet: "a spreadsheet"
            case .head: "your memory"
            }
        }
    }

    enum Pain: String, CaseIterable, Identifiable {
        case pricing = "Knowing what to charge", tracking = "Keeping orders straight",
             deposits = "Chasing deposits and payments", overbooking = "Saying no when I’m booked"
        var id: String { rawValue }
        var detail: String {
            switch self {
            case .pricing: "Covering costs and my time"
            case .tracking: "Dates, flavors, allergies, details"
            case .deposits: "Awkward reminders, late balances"
            case .overbooking: "Too many orders on one weekend"
            }
        }
    }

    enum Volume: String, CaseIterable, Identifiable {
        case few = "1–5 orders", some = "6–10 orders", many = "11–20 orders", lots = "More than 20"
        var id: String { rawValue }
        /// Starting limits (per day, per week); editable later in Settings › Capacity.
        var limits: (day: Int, week: Int) {
            switch self {
            case .few: (2, 6)
            case .some: (3, 10)
            case .many: (4, 20)
            case .lots: (6, 30)
            }
        }
        /// How many of this bake a week we assume in the "more a month" line.
        var exampleOrdersPerWeek: Int { self == .few ? 1 : 2 }
    }

    enum Goal: String, CaseIterable, Identifiable {
        case extra = "Extra spending money", bills = "Help pay the bills", fullTime = "Become my full-time job"
        var id: String { rawValue }
    }

    /// The bake priced on screen 7, with typical starting numbers.
    enum PriceItem: String, CaseIterable, Identifiable {
        case layer8 = "8″ layer cake", cake6 = "6″ cake", cookies = "Dozen cookies", cupcakes = "Dozen cupcakes", sourdough = "Sourdough loaf"
        case pie = "9″ fruit pie", rolls = "Dozen cinnamon rolls", macarons = "Dozen macarons", custom = "Something else"
        var id: String { rawValue }

        var defaults: (hours: Double, materials: Double) {
            switch self {
            case .layer8: (3.5, 18)
            case .cake6: (2.5, 13)
            case .cookies: (2.5, 10)
            case .cupcakes: (2, 12)
            case .sourdough: (0.25, 4)   // hands-on time per loaf when baking a batch
            case .pie: (1.5, 11)
            case .rolls: (1.5, 10)
            case .macarons: (2.5, 9)
            case .custom: (1, 8)
            }
        }

        /// The starter template and size this bake becomes.
        var template: (name: String, size: String) {
            switch self {
            case .layer8: ("Layer cake", "8″ two-layer")
            case .cake6: ("Layer cake", "6″ two-layer")
            case .cookies: ("Decorated sugar cookies", "Dozen")
            case .cupcakes: ("Cupcakes", "Dozen cupcakes")
            case .sourdough: ("Sourdough loaf", "Loaf")
            case .pie: ("Fruit pie", "9″ pie")
            case .rolls: ("Cinnamon rolls", "Dozen")
            case .macarons: ("Macarons", "Dozen")
            case .custom: ("", "Standard")   // built from what they type, see apply()
            }
        }

        var noun: String {
            switch self {
            case .layer8: "8″ cake"
            case .cake6: "6″ cake"
            case .cookies: "dozen cookies"
            case .cupcakes: "dozen cupcakes"
            case .sourdough: "loaf"
            case .pie: "pie"
            case .rolls: "dozen rolls"
            case .macarons: "dozen macarons"
            case .custom: "bake"
            }
        }

        static func options(for types: Set<Seed.BakeType>) -> [PriceItem] {
            var items: [PriceItem] = []
            if types.contains(.cakes) { items += [.layer8, .cake6] }
            if types.contains(.cookies) { items.append(.cookies) }
            if types.contains(.cupcakes) { items.append(.cupcakes) }
            if types.contains(.bread) { items.append(.sourdough) }
            if types.contains(.pies) { items.append(.pie) }
            if types.contains(.pastries) { items.append(.rolls) }
            if types.contains(.treats) { items.append(.macarons) }
            if types.isEmpty { items = [.layer8, .cake6] }
            items.append(.custom)   // anyone can price their own bake
            return items
        }
    }

    // MARK: Answers

    var bakeryName = ""
    var bakeTypes: Set<Seed.BakeType> = []
    var tracking: Set<Tracking> = []
    var pains: Set<Pain> = []
    var volume: Volume?
    var goal: Goal?
    var monthlyGoalText = ""
    private(set) var priceItem: PriceItem = .layer8
    /// What they call their bake when they pick "Something else".
    var customBakeName = ""
    var currentPriceText = ""
    var hours: Double = 3.5
    var materials: Double = 18
    var useSuggestedPrice = true
    var payments: Set<PaymentMethod> = []
    var handles: [PaymentMethod: String] = [:]

    /// What they want to earn an hour (slider on the price screen; becomes the bakery's rate).
    var rateValue: Double = 25
    var hourlyRate: Decimal { Decimal(rateValue.rounded()) }

    // Business defaults the reveal uses (same as a new Bakery).
    var marginPct: Decimal = 0.20
    var overhead: Decimal = 3
    var roundingStep: Decimal = 5

    private var customName: String { customBakeName.trimmingCharacters(in: .whitespaces) }
    /// "8″ cake", "dozen macarons", or what they typed for their own bake.
    var priceNoun: String { priceItem == .custom ? (customName.isEmpty ? "bake" : customName.lowercased()) : priceItem.noun }
    /// "8″ layer cake", or their own bake's name.
    var priceItemTitle: String { priceItem == .custom ? (customName.isEmpty ? "Your bake" : customName) : priceItem.rawValue }

    /// Picks the bake to price and resets the sliders to its typical numbers.
    func selectPriceItem(_ item: PriceItem) {
        guard item != priceItem else { return }
        priceItem = item
        hours = item.defaults.hours
        materials = item.defaults.materials
    }

    func togglePain(_ pain: Pain) {
        if pains.contains(pain) { pains.remove(pain) }
        else if pains.count < 2 { pains.insert(pain) }
    }

    // MARK: Pricing reveal

    var currentPrice: Decimal? {
        let cleaned = currentPriceText.filter { $0.isNumber || $0 == "." }
        guard let d = Decimal(string: cleaned), d > 0 else { return nil }
        return d
    }

    var monthlyGoal: Decimal? {
        let cleaned = monthlyGoalText.filter { $0.isNumber || $0 == "." }
        guard let d = Decimal(string: cleaned), d > 0 else { return nil }
        return d
    }

    private var hoursDecimal: Decimal { Decimal(string: String(format: "%.2f", hours)) ?? 0 }
    private var materialsDecimal: Decimal { Decimal(string: String(format: "%.2f", materials)) ?? 0 }

    var breakdown: PricingEngine.Breakdown {
        PricingEngine.price(.init(
            ingredientCost: materialsDecimal, packagingCost: 0, overheadPerOrder: overhead,
            laborHours: hoursDecimal, hourlyRate: hourlyRate, marginPct: marginPct, roundingStep: roundingStep
        ))
    }

    var suggestedPrice: Decimal { breakdown.price }
    /// The hourly rate the suggested price pays for their time: the rate they picked (lower only if
    /// rounding down ate into it). The 20% on top is profit, shown on its own, not folded into wages.
    var suggestedWage: Decimal { min(hourlyRate, breakdown.effectiveHourly ?? 0) }

    /// What's left at the suggested price after materials, overhead and their time.
    var suggestedProfit: Decimal {
        max(0, suggestedPrice - materialsDecimal - overhead - hoursDecimal * hourlyRate)
    }

    /// What they earn per hour at today's price after materials and overhead (can be negative).
    var currentWage: Decimal? {
        guard let p = currentPrice, hours > 0 else { return nil }
        return (p - materialsDecimal - overhead) / hoursDecimal
    }

    var isUndercharging: Bool { (currentPrice ?? 0) < suggestedPrice }

    /// Extra per month if `exampleOrdersPerWeek` of this bake sold at the suggested price.
    var extraPerMonth: Decimal {
        guard let p = currentPrice, isUndercharging else { return 0 }
        let perWeek = Decimal((volume ?? .some).exampleOrdersPerWeek)
        return PricingEngine.round((suggestedPrice - p) * perWeek * 52 / 12, scale: 0)
    }

    /// The price the product should end up with.
    var chosenPrice: Decimal { useSuggestedPrice ? suggestedPrice : (currentPrice ?? suggestedPrice) }
    var chosenWage: Decimal { useSuggestedPrice ? suggestedWage : max(0, currentWage ?? 0) }

    static func money(_ d: Decimal) -> String { Money.format(d) }
    static func wage(_ d: Decimal) -> String { Money.format(max(0, PricingEngine.round(d, scale: 0))) + "/hr" }

    // MARK: Apply

    /// Saves the answers: bakery profile, payment apps, capacity, starter products with the priced bake.
    func apply(context: ModelContext) {
        let bakery = (try? context.fetch(FetchDescriptor<Bakery>()))?.first ?? {
            let b = Bakery(); context.insert(b); return b
        }()
        let name = bakeryName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { bakery.name = name }
        bakery.hourlyRate = hourlyRate
        for m in payments where m == .venmo || m == .cashApp || m == .zelle {
            let handle = (handles[m] ?? "").trimmingCharacters(in: .whitespaces)
            bakery.paymentHandles[m.title] = handle
        }
        bakery.updatedAt = .now
        bakery.needsSync = true
        UserDefaults.standard.set(PaymentMethod.allCases.filter(payments.contains).map(\.rawValue), forKey: "preferredPaymentMethods")

        let limits = (volume ?? .some).limits
        let rules = (try? context.fetch(FetchDescriptor<CapacityRule>())) ?? []
        for (scope, limit) in [(CapacityScope.day, limits.day), (.week, limits.week)] {
            let rule = rules.first { $0.scope == scope } ?? {
                let r = CapacityRule(scope: scope); context.insert(r); return r
            }()
            rule.limitOrders = limit
            rule.updatedAt = .now
            rule.needsSync = true
        }

        var templates = (try? context.fetch(FetchDescriptor<ProductTemplate>())) ?? []
        if templates.isEmpty {
            for t in Seed.starterTemplates(for: Array(bakeTypes)) { context.insert(t); templates.append(t) }
        }
        // Their own bake: a product of its own, from what they typed.
        if priceItem == .custom {
            let name = customName.isEmpty ? "My bake" : customName
            let t = templates.first { $0.name == name } ?? {
                let t = ProductTemplate(name: name, category: "other", baseLaborHours: hoursDecimal, packagingCost: 0,
                                        sizeOptions: [SizeOption(name: "Standard", servings: 1, batchMultiplier: 1, laborHours: hoursDecimal)],
                                        designLevels: [], manualIngredientCost: materialsDecimal)
                context.insert(t)
                return t
            }()
            t.updatedAt = .now
            t.needsSync = true
            try? context.save()
            savePersonalization()
            return
        }

        // Make sure the bake they priced exists, and carries their hours and costs.
        let target = priceItem.template
        let template = templates.first { $0.name == target.name } ?? {
            let t = Seed.allStarterTemplates().first { $0.name == target.name } ?? Seed.starterTemplates()[0]
            context.insert(t)
            return t
        }()
        if let i = template.sizeOptions.firstIndex(where: { $0.name == target.size }) {
            var size = template.sizeOptions[i]
            size.laborHours = hoursDecimal
            template.sizeOptions[i] = size
            let ingredients = max(0, materialsDecimal - template.packagingCost)
            template.manualIngredientCost = size.batchMultiplier > 0 ? ingredients / size.batchMultiplier : ingredients
        }
        template.updatedAt = .now
        template.needsSync = true

        try? context.save()
        savePersonalization()
    }

    // MARK: Paywall personalization

    func savePersonalization() {
        let firstTracking = Tracking.allCases.first(where: tracking.contains)
        let secondTracking = Tracking.allCases.filter(tracking.contains).dropFirst().first
        let where_ = [firstTracking?.phrase, secondTracking?.phrase].compactMap { $0 }.joined(separator: " and ")
        let p = PaywallPersonal(
            confirmedTomorrow: (volume ?? .some).limits.day,
            bakeNoun: priceNoun,
            wageText: Self.wage(chosenWage),
            priceLine: currentPrice.map { cur in
                isUndercharging && useSuggestedPrice
                    ? "Your \(priceNoun) is \(Self.money(suggestedPrice)) now, not \(Self.money(cur))"
                    : "Your \(priceNoun) is priced to pay you"
            } ?? "Every bake priced to pay you",
            beforeOrders: where_.isEmpty ? "Digging back through old messages at midnight" : "Digging through \(where_) at midnight",
            beforePrice: currentPrice.map { "Guessing \(Self.money($0)) and hoping it covers butter" } ?? "Guessing a price and hoping it covers butter"
        )
        if let data = try? JSONEncoder().encode(p) { UserDefaults.standard.set(data, forKey: PaywallPersonal.key) }
    }
}

/// The Friday-night scene on the paywall, filled from onboarding answers (generic when absent).
struct PaywallPersonal: Codable, Equatable {
    static let key = "onboarding.paywallPersonal"

    var confirmedTomorrow: Int
    var bakeNoun: String
    var wageText: String
    var priceLine: String
    var beforeOrders: String
    var beforePrice: String

    static var saved: PaywallPersonal? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(PaywallPersonal.self, from: $0) }
    }

    static let generic = PaywallPersonal(
        confirmedTomorrow: 3, bakeNoun: "cake", wageText: "what your time is worth",
        priceLine: "Every bake priced to pay you",
        beforeOrders: "Digging through DMs and texts at midnight",
        beforePrice: "Guessing a price and hoping it covers butter"
    )
}

extension PaymentMethod {
    /// The baker's usual methods from onboarding; the first is the default when recording a payment.
    static var preferred: [PaymentMethod] {
        (UserDefaults.standard.stringArray(forKey: "preferredPaymentMethods") ?? []).compactMap(PaymentMethod.init(rawValue:))
    }
}
