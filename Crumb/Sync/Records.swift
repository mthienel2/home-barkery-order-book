import Foundation

// Wire formats for Supabase tables. Property names match the Postgres columns (snake_case)
// so the default PostgREST encoder/decoder can be used as-is.
// swiftlint:disable identifier_name

struct BakeryRecord: Codable {
    var id: UUID
    var name: String
    var slug: String?
    var bio: String
    var city: String
    var timezone: String
    var hourly_rate: Decimal
    var margin_pct: Decimal
    var overhead_per_order: Decimal
    var rounding_step: Decimal
    var deposit_pct_default: Decimal
    var balance_reminder_days: Int
    var payment_handles: [String: String]
    var updated_at: Date

    @MainActor init(_ b: Bakery) {
        id = b.id; name = b.name; slug = b.slug; bio = b.bio; city = b.city; timezone = b.timezone
        hourly_rate = b.hourlyRate; margin_pct = b.marginPct; overhead_per_order = b.overheadPerOrder
        rounding_step = b.roundingStep; deposit_pct_default = b.depositPctDefault
        balance_reminder_days = b.balanceReminderDays; payment_handles = b.paymentHandles; updated_at = b.updatedAt
    }

    @MainActor func apply(to b: Bakery) {
        b.name = name; b.slug = slug; b.bio = bio; b.city = city; b.timezone = timezone
        b.hourlyRate = hourly_rate; b.marginPct = margin_pct; b.overheadPerOrder = overhead_per_order
        b.roundingStep = rounding_step; b.depositPctDefault = deposit_pct_default
        b.balanceReminderDays = balance_reminder_days; b.paymentHandles = payment_handles; b.updatedAt = updated_at
    }
}

struct CustomerRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var name: String
    var phone: String
    var email: String
    var allergies: String
    var birthday: String?   // yyyy-MM-dd
    var notes: String
    var updated_at: Date

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    @MainActor init(_ c: Customer, bakery: UUID) {
        id = c.id; bakery_id = bakery; name = c.name; phone = c.phone; email = c.email
        allergies = c.allergies; birthday = c.birthday.map(Self.dayFormatter.string(from:)); notes = c.notes
        updated_at = c.updatedAt
    }

    @MainActor func apply(to c: Customer) {
        c.name = name; c.phone = phone; c.email = email; c.allergies = allergies
        c.birthday = birthday.flatMap(Self.dayFormatter.date(from:)); c.notes = notes
        c.updatedAt = updated_at; c.needsSync = false
    }
}

struct ProductRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var name: String
    var category: String
    var base_labor_h: Decimal
    var packaging_cost: Decimal
    var manual_ingredient_cost: Decimal
    var recipe_id: UUID?
    var size_options: [SizeOption]
    var flavor_options: [String]
    var design_levels: [DesignLevelOption]
    var show_price: Bool
    var min_lead_days: Int
    var is_public: Bool
    var asks_servings: Bool
    var asks_filling: Bool
    var updated_at: Date

    @MainActor init(_ p: ProductTemplate, bakery: UUID) {
        id = p.id; bakery_id = bakery; name = p.name; category = p.category
        base_labor_h = p.baseLaborHours; packaging_cost = p.packagingCost; manual_ingredient_cost = p.manualIngredientCost
        recipe_id = p.recipe?.id
        size_options = p.sizeOptions; flavor_options = p.flavorOptions; design_levels = p.designLevels
        show_price = p.showPrice; min_lead_days = p.minLeadDays; is_public = p.isPublic; updated_at = p.updatedAt
        asks_servings = p.asksServings; asks_filling = p.asksFilling
    }

    @MainActor func apply(to p: ProductTemplate) {
        p.name = name; p.category = category; p.baseLaborHours = base_labor_h; p.packagingCost = packaging_cost
        p.manualIngredientCost = manual_ingredient_cost; p.sizeOptions = size_options; p.flavorOptions = flavor_options
        p.designLevels = design_levels; p.showPrice = show_price; p.minLeadDays = min_lead_days; p.isPublic = is_public
        p.asksServings = asks_servings; p.asksFilling = asks_filling
        p.updatedAt = updated_at; p.needsSync = false
    }
}

struct CapacityRuleRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var scope: String
    var weekday: Int?
    var limit_orders: Int?
    var limit_units: Decimal?
    var updated_at: Date

    @MainActor init(_ r: CapacityRule, bakery: UUID) {
        id = r.id; bakery_id = bakery; scope = r.scopeRaw; weekday = r.weekday
        limit_orders = r.limitOrders; limit_units = r.limitUnits; updated_at = r.updatedAt
    }

    @MainActor func apply(to r: CapacityRule) {
        r.scopeRaw = scope; r.weekday = weekday; r.limitOrders = limit_orders; r.limitUnits = limit_units
        r.updatedAt = updated_at; r.needsSync = false
    }

    // Encode nil limits as JSON null so clearing a limit reaches the server.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(bakery_id, forKey: .bakery_id); try c.encode(scope, forKey: .scope)
        try c.encode(weekday, forKey: .weekday); try c.encode(limit_orders, forKey: .limit_orders)
        try c.encode(limit_units, forKey: .limit_units); try c.encode(updated_at, forKey: .updated_at)
    }
}

struct BlackoutRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var date: String
    var reason: String
    var updated_at: Date

    static var dayFormatter: DateFormatter { CustomerRecord.dayFormatter }

    @MainActor init(_ d: BlackoutDate, bakery: UUID) {
        id = d.id; bakery_id = bakery; date = Self.dayFormatter.string(from: d.date); reason = d.reason; updated_at = d.updatedAt
    }
}

struct OrderRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var customer_id: UUID?
    var status: String
    var source: String
    var title: String
    var pickup_at: Date
    var pickup_window_end: Date?
    var fulfillment: String
    var address: String
    var delivery_fee: Decimal
    var servings: Int?
    var flavors: String
    var fillings: String
    var design_notes: String
    var notes: String
    var allergens: [String]
    var dietary_flags: [String]
    var price_total: Decimal
    var deposit_due: Decimal
    var deposit_paid_at: Date?
    var balance_paid_at: Date?
    var payment_method: String?
    var capacity_units: Decimal
    var quote_snapshot: QuoteSnapshot?
    var created_at: Date
    var updated_at: Date

    @MainActor init(_ o: Order, bakery: UUID) {
        id = o.id; bakery_id = bakery; customer_id = o.customer?.id; status = o.statusRaw; source = o.source
        title = o.title; pickup_at = o.pickupAt; pickup_window_end = o.pickupWindowEnd; fulfillment = o.fulfillmentRaw
        address = o.address; delivery_fee = o.deliveryFee; servings = o.servings; flavors = o.flavors
        fillings = o.fillings; design_notes = o.designNotes; notes = o.internalNotes; allergens = o.allergens
        dietary_flags = o.dietaryFlags; price_total = o.priceTotal; deposit_due = o.depositDue
        deposit_paid_at = o.depositPaidAt; balance_paid_at = o.balancePaidAt; payment_method = o.paymentMethodRaw
        capacity_units = o.capacityUnits
        quote_snapshot = o.quoteSnapshot.flatMap { try? JSONDecoder().decode(QuoteSnapshot.self, from: $0) }
        created_at = o.createdAt; updated_at = o.updatedAt
    }

    @MainActor func apply(to o: Order) {
        o.statusRaw = status; o.source = source; o.title = title; o.pickupAt = pickup_at; o.pickupWindowEnd = pickup_window_end
        o.fulfillmentRaw = fulfillment; o.address = address; o.deliveryFee = delivery_fee; o.servings = servings
        o.flavors = flavors; o.fillings = fillings; o.designNotes = design_notes; o.internalNotes = notes
        o.allergens = allergens; o.dietaryFlags = dietary_flags; o.priceTotal = price_total; o.depositDue = deposit_due
        o.depositPaidAt = deposit_paid_at; o.balancePaidAt = balance_paid_at; o.paymentMethodRaw = payment_method
        o.capacityUnits = capacity_units
        o.quoteSnapshot = quote_snapshot.flatMap { try? JSONEncoder().encode($0) }
        o.createdAt = created_at; o.updatedAt = updated_at
    }

    // Explicit nulls so clearing deposit/balance dates or the customer reaches the server.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(bakery_id, forKey: .bakery_id); try c.encode(customer_id, forKey: .customer_id)
        try c.encode(status, forKey: .status); try c.encode(source, forKey: .source); try c.encode(title, forKey: .title)
        try c.encode(pickup_at, forKey: .pickup_at); try c.encode(pickup_window_end, forKey: .pickup_window_end)
        try c.encode(fulfillment, forKey: .fulfillment); try c.encode(address, forKey: .address)
        try c.encode(delivery_fee, forKey: .delivery_fee); try c.encode(servings, forKey: .servings)
        try c.encode(flavors, forKey: .flavors); try c.encode(fillings, forKey: .fillings)
        try c.encode(design_notes, forKey: .design_notes); try c.encode(notes, forKey: .notes)
        try c.encode(allergens, forKey: .allergens); try c.encode(dietary_flags, forKey: .dietary_flags)
        try c.encode(price_total, forKey: .price_total); try c.encode(deposit_due, forKey: .deposit_due)
        try c.encode(deposit_paid_at, forKey: .deposit_paid_at); try c.encode(balance_paid_at, forKey: .balance_paid_at)
        try c.encode(payment_method, forKey: .payment_method); try c.encode(capacity_units, forKey: .capacity_units)
        try c.encode(quote_snapshot, forKey: .quote_snapshot)
        try c.encode(created_at, forKey: .created_at); try c.encode(updated_at, forKey: .updated_at)
    }
}

struct OrderItemRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var order_id: UUID
    var product_id: UUID?
    var options: OrderItemOptions
    var qty: Int
    var unit_price: Decimal
    var updated_at: Date

    @MainActor init(_ i: OrderItem, order: UUID, bakery: UUID) {
        id = i.id; bakery_id = bakery; order_id = order; product_id = i.product?.id
        options = i.options; qty = i.qty; unit_price = i.unitPrice; updated_at = .now
    }
}

struct PaymentRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var order_id: UUID
    var kind: String
    var amount: Decimal
    var method: String
    var created_at: Date

    @MainActor init(_ p: PaymentEntry, order: UUID, bakery: UUID) {
        id = p.id; bakery_id = bakery; order_id = order; kind = p.kindRaw; amount = p.amount
        method = p.methodRaw; created_at = p.createdAt
    }
}

struct OrderPhotoRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var order_id: UUID
    var storage_path: String
    var kind: String
}

struct IngredientRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var name: String
    var purchase_unit: String
    var purchase_qty: Decimal
    var purchase_cost: Decimal
    var updated_at: Date

    @MainActor init(_ i: Ingredient, bakery: UUID) {
        id = i.id; bakery_id = bakery; name = i.name; purchase_unit = i.purchaseUnit
        purchase_qty = i.purchaseQty; purchase_cost = i.purchaseCost; updated_at = i.updatedAt
    }

    @MainActor func apply(to i: Ingredient) {
        i.name = name; i.purchaseUnit = purchase_unit; i.purchaseQty = purchase_qty; i.purchaseCost = purchase_cost
        i.updatedAt = updated_at; i.needsSync = false
    }
}

struct RecipeRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var name: String
    var yield_note: String
    var updated_at: Date

    @MainActor init(_ r: Recipe, bakery: UUID) {
        id = r.id; bakery_id = bakery; name = r.name; yield_note = r.yieldNote; updated_at = r.updatedAt
    }

    @MainActor func apply(to r: Recipe) {
        r.name = name; r.yieldNote = yield_note; r.updatedAt = updated_at; r.needsSync = false
    }
}

struct RecipeItemRecord: Codable {
    var id: UUID
    var bakery_id: UUID
    var recipe_id: UUID
    var ingredient_id: UUID
    var qty: Decimal
    var unit: String
}
