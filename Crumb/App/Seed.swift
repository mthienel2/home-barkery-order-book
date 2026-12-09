import Foundation
import SwiftData

/// First-run defaults and debug/preview sample data.
enum Seed {
    /// Creates the bakery row, default capacity and three starter templates if the store is empty.
    /// (Week 4: onboarding answers will pick which templates to pre-load.)
    @MainActor
    static func ensureDefaults(in context: ModelContext) {
        let existing = (try? context.fetchCount(FetchDescriptor<Bakery>())) ?? 0
        guard existing == 0 else { return }

        context.insert(Bakery(name: ""))
        context.insert(CapacityRule(scope: .day, limitOrders: 3))
        context.insert(CapacityRule(scope: .week, limitOrders: 10))

        for template in starterTemplates() { context.insert(template) }
        try? context.save()
    }

    static func starterTemplates() -> [ProductTemplate] {
        let layerCake = ProductTemplate(
            name: "Layer cake",
            category: "cake",
            baseLaborHours: Decimal(string: "2.5")!,
            packagingCost: 4,
            sizeOptions: [
                SizeOption(name: "6″ two-layer", servings: 12, batchMultiplier: PricingEngine.panScale(diameterInches: 6), laborHours: 2),
                SizeOption(name: "8″ two-layer", servings: 20, batchMultiplier: 1, laborHours: Decimal(string: "2.5")!),
                SizeOption(name: "10″ two-layer", servings: 38, batchMultiplier: PricingEngine.panScale(diameterInches: 10), laborHours: Decimal(string: "3.5")!, capacityUnits: Decimal(string: "1.5")!),
            ],
            flavorOptions: ["Vanilla bean", "Chocolate", "Lemon", "Red velvet", "Funfetti"],
            manualIngredientCost: 14
        )
        let tiered = ProductTemplate(
            name: "Two-tier cake",
            category: "cake",
            baseLaborHours: 5,
            packagingCost: 9,
            sizeOptions: [
                SizeOption(name: "6″ + 8″ two-tier", servings: 32, batchMultiplier: Decimal(string: "1.5625")!, laborHours: 5, capacityUnits: 2),
            ],
            flavorOptions: ["Vanilla bean", "Chocolate", "Lemon"],
            manualIngredientCost: 14
        )
        let cookies = ProductTemplate(
            name: "Decorated sugar cookies",
            category: "cookies",
            baseLaborHours: Decimal(string: "1.5")!,
            packagingCost: Decimal(string: "2.50")!,
            sizeOptions: [
                SizeOption(name: "Dozen", servings: 12, batchMultiplier: 1, laborHours: Decimal(string: "1.5")!, capacityUnits: Decimal(string: "0.5")!),
            ],
            flavorOptions: ["Vanilla", "Almond", "Lemon"],
            designLevels: [
                DesignLevelOption(name: "Simple", example: "One color, sprinkles", extraHours: 0),
                DesignLevelOption(name: "Detailed", example: "Two to three colors, lettering", extraHours: 1),
                DesignLevelOption(name: "Elaborate", example: "Hand-painted, many colors", extraHours: 2),
            ],
            manualIngredientCost: Decimal(string: "7.25")!
        )
        return [layerCake, tiered, cookies]
    }

    /// Orders matching the Sprinkles mockups, relative to today. Launch with `-seedSampleData` (DEBUG only).
    @MainActor
    static func sampleOrders(in context: ModelContext) {
        let hasOrders = ((try? context.fetchCount(FetchDescriptor<Order>())) ?? 0) > 0
        guard !hasOrders else { return }
        let cal = Calendar.current
        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: .now))!
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }

        let maya = Customer(name: "Maya Rivera", phone: "555-0101", allergies: "")
        let jordan = Customer(name: "Jordan Kim")
        let priya = Customer(name: "Priya Shah")
        let alex = Customer(name: "Alex Turner")
        let sam = Customer(name: "Sam Walsh")
        let leah = Customer(name: "Leah Moore")
        for customer in [maya, jordan, priya, alex, sam, leah] { context.insert(customer) }

        func order(_ c: Customer, _ title: String, _ status: OrderStatus, _ date: Date, price: Decimal, deposit: Decimal, depositPaid: Bool = false, paidInFull: Bool = false) -> Order {
            let o = Order(customer: c, status: status, title: title, pickupAt: date, priceTotal: price, depositDue: deposit)
            context.insert(o)
            if depositPaid || paidInFull {
                o.depositPaidAt = cal.date(byAdding: .day, value: -7, to: .now)
                o.payments.append(PaymentEntry(kind: .deposit, amount: deposit, method: .venmo, at: o.depositPaidAt!))
            }
            if paidInFull {
                o.balancePaidAt = .now
                o.payments.append(PaymentEntry(kind: .balance, amount: price - deposit, method: .cash))
            }
            return o
        }

        let m = order(maya, "8″ two-layer vanilla", .confirmed, at(0, 14), price: 130, deposit: 65, depositPaid: true)
        m.servings = 20
        m.flavors = "Vanilla bean"
        m.fillings = "Raspberry"
        m.designNotes = "Pink drip, “Happy 30th”"
        m.allergens = ["Dairy", "Eggs", "Wheat"]
        m.paymentMethod = .venmo
        _ = order(jordan, "Dozen sugar cookies", .confirmed, at(0, 15, 30), price: 48, deposit: 24, depositPaid: true)
        _ = order(priya, "6″ lemon cake", .ready, at(0, 17), price: 80, deposit: 40, paidInFull: true)
        _ = order(alex, "Baby shower cookie set", .inquiry, at(6, 12), price: 0, deposit: 0)
        _ = order(sam, "Two-tier birthday cake", .quoted, at(1, 11), price: 240, deposit: 120)
        _ = order(leah, "Dozen cupcakes", .confirmed, at(1, 13), price: 42, deposit: 21, depositPaid: true)
        _ = order(maya, "Dozen cupcakes", .completed, at(-5, 13), price: 42, deposit: 21, paidInFull: true)

        context.insert(BlackoutDate(date: at(13, 0), reason: "Holiday"))
        try? context.save()
    }
}
