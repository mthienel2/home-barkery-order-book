import Foundation
import SwiftData

// SwiftData is the local, offline-first cache. Every model mirrors a Supabase table
// (see supabase/migrations) and carries `id`, `updatedAt` and `needsSync` so the
// SyncService can push changed rows and pull remote ones (last write wins).

// MARK: - Value types stored as JSON

struct SizeOption: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var name: String            // "8″ two-layer"
    var servings: Int
    var batchMultiplier: Decimal // recipe batches needed (by pan area)
    var laborHours: Decimal      // base hours for this size
    var capacityUnits: Decimal = 1 // "cake units" used by capacity limits
}

struct DesignLevelOption: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var example: String
    var extraHours: Decimal

    static let defaults: [DesignLevelOption] = [
        .init(name: "Simple", example: "Smooth buttercream, piped border", extraHours: 0),
        .init(name: "Detailed", example: "Drip, fresh flowers, lettering", extraHours: 1),
        .init(name: "Elaborate", example: "Hand-painted, sugar flowers, figurines", extraHours: 3),
    ]
}

struct OrderItemOptions: Codable, Hashable {
    var sizeName: String?
    var servings: Int?
    var flavor: String?
    var filling: String?
    var designLevel: String?
}

// MARK: - Enums (stored as raw strings)

enum OrderStatus: String, Codable, CaseIterable, Identifiable {
    case inquiry, quoted, confirmed, inProgress = "in_progress", ready, completed, cancelled
    var id: String { rawValue }

    var title: String {
        switch self {
        case .inquiry: "Inquiry"
        case .quoted: "Quoted"
        case .confirmed: "Confirmed"
        case .inProgress: "Baking"
        case .ready: "Ready"
        case .completed: "Done"
        case .cancelled: "Cancelled"
        }
    }

    /// The happy path shown in the order-detail progress bar.
    static let progression: [OrderStatus] = [.inquiry, .quoted, .confirmed, .inProgress, .ready, .completed]

    /// Statuses a baker can pick by hand.
    static let selectable: [OrderStatus] = progression + [.cancelled]

    var isOpen: Bool { self != .completed && self != .cancelled }
    var needsReply: Bool { self == .inquiry }
}

enum Fulfillment: String, Codable, CaseIterable { case pickup, delivery }

enum PaymentMethod: String, Codable, CaseIterable, Identifiable {
    case venmo, cashApp = "cash_app", zelle, cash, card, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .venmo: "Venmo"
        case .cashApp: "Cash App"
        case .zelle: "Zelle"
        case .cash: "Cash"
        case .card: "Card"
        case .other: "Other"
        }
    }
}

enum PaymentKind: String, Codable { case deposit, balance, refund }
enum PhotoKind: String, Codable { case inspiration, finished }
enum CapacityScope: String, Codable { case day, week, weekday }

enum Allergen: String, CaseIterable, Identifiable {
    case dairy = "Dairy", eggs = "Eggs", wheat = "Wheat", nuts = "Nuts", peanuts = "Peanuts", soy = "Soy", sesame = "Sesame"
    var id: String { rawValue }
}

// MARK: - Bakery (one per baker; business-wide settings)

@Model
final class Bakery {
    @Attribute(.unique) var id: UUID
    var name: String
    var slug: String?
    var city: String
    var timezone: String
    var bio: String
    var logoData: Data?
    var hourlyRate: Decimal
    var marginPct: Decimal
    var overheadPerOrder: Decimal
    var roundingStep: Decimal
    var depositPctDefault: Decimal
    var balanceReminderDays: Int
    var paymentHandles: [String: String]
    var plan: String
    var updatedAt: Date
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        name: String = "",
        city: String = "",
        hourlyRate: Decimal = 25,
        marginPct: Decimal = 0.20,
        overheadPerOrder: Decimal = 3,
        roundingStep: Decimal = 5,
        depositPctDefault: Decimal = 0.50
    ) {
        self.id = id
        self.name = name
        self.city = city
        self.timezone = TimeZone.current.identifier
        self.bio = ""
        self.hourlyRate = hourlyRate
        self.marginPct = marginPct
        self.overheadPerOrder = overheadPerOrder
        self.roundingStep = roundingStep
        self.depositPctDefault = depositPctDefault
        self.balanceReminderDays = 3
        self.paymentHandles = [:]
        self.plan = "pro"
        self.updatedAt = .now
        self.needsSync = true
    }
}

// MARK: - Costing library

@Model
final class Ingredient {
    @Attribute(.unique) var id: UUID
    var name: String
    var purchaseUnit: String   // see `Units`
    var purchaseQty: Decimal
    var purchaseCost: Decimal
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), name: String, purchaseUnit: String, purchaseQty: Decimal, purchaseCost: Decimal) {
        self.id = id
        self.name = name
        self.purchaseUnit = purchaseUnit
        self.purchaseQty = purchaseQty
        self.purchaseCost = purchaseCost
        self.updatedAt = .now
        self.needsSync = true
    }

    var costPerUnit: Decimal { purchaseQty > 0 ? purchaseCost / purchaseQty : 0 }
}

@Model
final class Recipe {
    @Attribute(.unique) var id: UUID
    var name: String
    var yieldNote: String
    @Relationship(deleteRule: .cascade, inverse: \RecipeItem.recipe) var items: [RecipeItem] = []
    @Relationship(deleteRule: .nullify, inverse: \ProductTemplate.recipe) var products: [ProductTemplate] = []
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), name: String, yieldNote: String = "") {
        self.id = id
        self.name = name
        self.yieldNote = yieldNote
        self.updatedAt = .now
        self.needsSync = true
    }

    /// Cost of one batch: each item converted into its ingredient's purchase unit.
    var batchCost: Decimal {
        items.reduce(0) { $0 + $1.cost }
    }
}

@Model
final class RecipeItem {
    @Attribute(.unique) var id: UUID
    var recipe: Recipe?
    var ingredient: Ingredient?
    var qty: Decimal
    var unit: String

    init(id: UUID = UUID(), ingredient: Ingredient, qty: Decimal, unit: String) {
        self.id = id
        self.ingredient = ingredient
        self.qty = qty
        self.unit = unit
    }

    /// False when the recipe unit can't be converted to how the ingredient is bought (e.g. cups vs grams).
    var isConvertible: Bool {
        guard let ingredient else { return false }
        return Units.convert(qty, from: unit, to: ingredient.purchaseUnit) != nil
    }

    var cost: Decimal {
        guard let ingredient, let qtyInPurchaseUnit = Units.convert(qty, from: unit, to: ingredient.purchaseUnit) else { return 0 }
        return qtyInPurchaseUnit * ingredient.costPerUnit
    }
}

@Model
final class ProductTemplate {
    @Attribute(.unique) var id: UUID
    var name: String
    var category: String
    var recipe: Recipe?
    var baseLaborHours: Decimal
    var packagingCost: Decimal
    var sizeOptions: [SizeOption]
    var flavorOptions: [String]
    var designLevels: [DesignLevelOption]
    var showPrice: Bool
    var minLeadDays: Int
    var isPublic: Bool
    /// Fallback when there is no recipe yet: cost of one batch of ingredients.
    var manualIngredientCost: Decimal
    /// For "Other" products: whether the order form asks for servings / a filling.
    var asksServings: Bool = false
    var asksFilling: Bool = false
    var updatedAt: Date
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        name: String,
        category: String = "cake",
        recipe: Recipe? = nil,
        baseLaborHours: Decimal = 2,
        packagingCost: Decimal = 4,
        sizeOptions: [SizeOption] = [],
        flavorOptions: [String] = [],
        designLevels: [DesignLevelOption] = DesignLevelOption.defaults,
        manualIngredientCost: Decimal = 0
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.recipe = recipe
        self.baseLaborHours = baseLaborHours
        self.packagingCost = packagingCost
        self.sizeOptions = sizeOptions
        self.flavorOptions = flavorOptions
        self.designLevels = designLevels
        self.showPrice = true
        self.minLeadDays = 7
        self.isPublic = false
        self.manualIngredientCost = manualIngredientCost
        self.updatedAt = .now
        self.needsSync = true
    }

    var batchCost: Decimal { recipe.map(\.batchCost) ?? manualIngredientCost }

    func pricingInput(size: SizeOption?, designLevel: DesignLevelOption?, bakery: Bakery) -> PricingEngine.Input {
        let multiplier = size?.batchMultiplier ?? 1
        let hours = (size?.laborHours ?? baseLaborHours) + (designLevel?.extraHours ?? 0)
        return .init(
            ingredientCost: batchCost * multiplier,
            packagingCost: packagingCost,
            overheadPerOrder: bakery.overheadPerOrder,
            laborHours: hours,
            hourlyRate: bakery.hourlyRate,
            marginPct: bakery.marginPct,
            roundingStep: bakery.roundingStep
        )
    }
}

// MARK: - Customers

@Model
final class Customer {
    @Attribute(.unique) var id: UUID
    var name: String
    var phone: String
    var email: String
    var allergies: String
    var birthday: Date?
    var notes: String
    @Relationship(inverse: \Order.customer) var orders: [Order] = []
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), name: String, phone: String = "", email: String = "", allergies: String = "", birthday: Date? = nil, notes: String = "") {
        self.id = id
        self.name = name
        self.phone = phone
        self.email = email
        self.allergies = allergies
        self.birthday = birthday
        self.notes = notes
        self.updatedAt = .now
        self.needsSync = true
    }

    var totalSpent: Decimal {
        orders.filter { $0.status == .completed }.reduce(0) { $0 + $1.priceTotal }
    }

    /// "Maya R." style display name used across the mockups.
    var shortName: String {
        let parts = name.split(separator: " ")
        guard parts.count > 1, let initial = parts.last?.first else { return name }
        return "\(parts.first!) \(initial)."
    }
}

// MARK: - Orders

@Model
final class Order {
    @Attribute(.unique) var id: UUID
    var customer: Customer?
    var statusRaw: String
    var source: String              // "app" | "shop"
    var title: String               // "8″ two-layer vanilla"
    var pickupAt: Date
    var pickupWindowEnd: Date?
    var fulfillmentRaw: String
    var address: String
    var deliveryFee: Decimal
    var servings: Int?
    var flavors: String
    var fillings: String
    var designNotes: String
    var internalNotes: String
    var allergens: [String]
    var dietaryFlags: [String]
    var priceTotal: Decimal
    var depositDue: Decimal
    var depositPaidAt: Date?
    var balancePaidAt: Date?
    var paymentMethodRaw: String?
    var capacityUnits: Decimal
    var quoteSnapshot: Data?
    @Relationship(deleteRule: .cascade, inverse: \OrderItem.order) var items: [OrderItem] = []
    @Relationship(deleteRule: .cascade, inverse: \OrderPhoto.order) var photos: [OrderPhoto] = []
    @Relationship(deleteRule: .cascade, inverse: \PaymentEntry.order) var payments: [PaymentEntry] = []
    var createdAt: Date
    var updatedAt: Date
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        customer: Customer? = nil,
        status: OrderStatus = .quoted,
        title: String = "",
        pickupAt: Date,
        priceTotal: Decimal = 0,
        depositDue: Decimal = 0
    ) {
        self.id = id
        self.customer = customer
        self.statusRaw = status.rawValue
        self.source = "app"
        self.title = title
        self.pickupAt = pickupAt
        self.fulfillmentRaw = Fulfillment.pickup.rawValue
        self.address = ""
        self.deliveryFee = 0
        self.flavors = ""
        self.fillings = ""
        self.designNotes = ""
        self.internalNotes = ""
        self.allergens = []
        self.dietaryFlags = []
        self.priceTotal = priceTotal
        self.depositDue = depositDue
        self.capacityUnits = 1
        self.createdAt = .now
        self.updatedAt = .now
        self.needsSync = true
    }

    var status: OrderStatus {
        get { OrderStatus(rawValue: statusRaw) ?? .inquiry }
        set { statusRaw = newValue.rawValue }
    }

    var fulfillment: Fulfillment {
        get { Fulfillment(rawValue: fulfillmentRaw) ?? .pickup }
        set { fulfillmentRaw = newValue.rawValue }
    }

    var paymentMethod: PaymentMethod? {
        get { paymentMethodRaw.flatMap(PaymentMethod.init(rawValue:)) }
        set { paymentMethodRaw = newValue?.rawValue }
    }

    var total: Decimal { priceTotal + (fulfillment == .delivery ? deliveryFee : 0) }
    var amountPaid: Decimal {
        payments.reduce(0) { $0 + ($1.kind == .refund ? -$1.amount : $1.amount) }
    }
    var balanceDue: Decimal { max(0, total - amountPaid) }
    var isPaidInFull: Bool { balancePaidAt != nil || (total > 0 && balanceDue == 0) }
    var isDepositPaid: Bool { depositPaidAt != nil }

    func touch() {
        updatedAt = .now
        needsSync = true
    }
}

@Model
final class OrderItem {
    @Attribute(.unique) var id: UUID
    var order: Order?
    var product: ProductTemplate?
    var options: OrderItemOptions
    var qty: Int
    var unitPrice: Decimal

    init(id: UUID = UUID(), product: ProductTemplate?, options: OrderItemOptions, qty: Int = 1, unitPrice: Decimal) {
        self.id = id
        self.product = product
        self.options = options
        self.qty = qty
        self.unitPrice = unitPrice
    }
}

@Model
final class OrderPhoto {
    @Attribute(.unique) var id: UUID
    var order: Order?
    var kindRaw: String
    /// Path in the private `order-photos` bucket once uploaded.
    var storagePath: String?
    @Attribute(.externalStorage) var imageData: Data?
    var createdAt: Date

    init(id: UUID = UUID(), kind: PhotoKind = .inspiration, imageData: Data?) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.imageData = imageData
        self.createdAt = .now
    }
}

@Model
final class PaymentEntry {
    @Attribute(.unique) var id: UUID
    var order: Order?
    var kindRaw: String
    var amount: Decimal
    var methodRaw: String
    var createdAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), kind: PaymentKind, amount: Decimal, method: PaymentMethod, at date: Date = .now) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.amount = amount
        self.methodRaw = method.rawValue
        self.createdAt = date
        self.needsSync = true
    }

    var kind: PaymentKind { PaymentKind(rawValue: kindRaw) ?? .deposit }
    var method: PaymentMethod { PaymentMethod(rawValue: methodRaw) ?? .other }
}

// MARK: - Capacity

@Model
final class CapacityRule {
    @Attribute(.unique) var id: UUID
    var scopeRaw: String
    /// 1 = Sunday … 7 = Saturday, only for `.weekday` rules.
    var weekday: Int?
    var limitOrders: Int?
    var limitUnits: Decimal?
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), scope: CapacityScope, weekday: Int? = nil, limitOrders: Int? = nil, limitUnits: Decimal? = nil) {
        self.id = id
        self.scopeRaw = scope.rawValue
        self.weekday = weekday
        self.limitOrders = limitOrders
        self.limitUnits = limitUnits
        self.updatedAt = .now
        self.needsSync = true
    }

    var scope: CapacityScope { CapacityScope(rawValue: scopeRaw) ?? .day }
}

@Model
final class BlackoutDate {
    @Attribute(.unique) var id: UUID
    /// Start of the blocked day in the bakery's calendar.
    var date: Date
    var reason: String
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), date: Date, reason: String = "") {
        self.id = id
        self.date = Calendar.current.startOfDay(for: date)
        self.reason = reason
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// Rows deleted locally that still need deleting on the server.
@Model
final class PendingDeletion {
    var table: String
    var rowID: UUID
    var createdAt: Date

    init(table: String, rowID: UUID) {
        self.table = table
        self.rowID = rowID
        self.createdAt = .now
    }
}

enum CrumbSchema {
    static let models: [any PersistentModel.Type] = [
        Bakery.self, Ingredient.self, Recipe.self, RecipeItem.self, ProductTemplate.self,
        Customer.self, Order.self, OrderItem.self, OrderPhoto.self, PaymentEntry.self,
        CapacityRule.self, BlackoutDate.self, PendingDeletion.self,
    ]
}
