import SwiftUI
import SwiftData
import PhotosUI
import UIKit

/// Mockup: project/AppNewOrder.dc.html — one scrolling form; the product template fills in
/// price and deposit, the design level updates the price live, the pickup shows the day's load.
/// Used for new orders, editing, and "same as last time" (duplicate).
struct NewOrderView: View {
    enum Mode { case new, edit(Order), duplicate(Order) }

    let mode: Mode
    init() { mode = .new }
    init(editing order: Order) { mode = .edit(order) }
    init(duplicating order: Order) { mode = .duplicate(order) }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var bakeries: [Bakery]
    @Query(sort: \ProductTemplate.name) private var templates: [ProductTemplate]
    @Query(sort: \Customer.name) private var customers: [Customer]
    @Query private var orders: [Order]
    @Query private var rules: [CapacityRule]
    @Query private var blackouts: [BlackoutDate]

    // Draft
    @State private var customer: Customer?
    @State private var template: ProductTemplate?
    @State private var sizeID: UUID?
    @State private var designLevelName = "Simple"
    @State private var quantity = 1
    @State private var flavor = ""
    @State private var filling = ""
    @State private var designNotes = ""
    @State private var internalNotes = ""
    @State private var pickupDate = Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: .now)!)!
    @State private var fulfillment: Fulfillment = .pickup
    @State private var address = ""
    @State private var deliveryFeeText = ""
    @State private var allergens: Set<String> = []
    @State private var priceOverrideText = ""
    @State private var overridePrice = false
    @State private var depositPct: Decimal = 0.5
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var photoData: [Data] = []
    @State private var showCustomerPicker = false
    @State private var showProductPicker = false
    @State private var loaded = false

    private var bakery: Bakery? { bakeries.first }
    private var editingOrder: Order? {
        switch mode {
        case .edit(let o): return o
        default: return nil
        }
    }

    private var size: SizeOption? {
        template?.sizeOptions.first { $0.id == sizeID } ?? template?.orderedSizes.first
    }
    private var designLevel: DesignLevelOption? {
        template?.designLevels.first { $0.name == designLevelName }
    }
    private var breakdown: PricingEngine.Breakdown? {
        guard let template, let bakery else { return nil }
        return PricingEngine.price(template.pricingInput(size: size, designLevel: designLevel, bakery: bakery))
    }
    /// The order total: the suggested price for one, times the quantity (a hand-set price is the total).
    private var price: Decimal {
        if overridePrice, let v = Decimal(string: priceOverrideText, locale: .current) { return v }
        return (breakdown?.price ?? 0) * Decimal(quantity)
    }
    private var deposit: Decimal { DepositCalculator.deposit(total: price, pct: depositPct) }

    private var planner: CapacityPlanner {
        CapacityPlanner(orders: orders, rules: rules, blackouts: blackouts, excluding: editingOrder)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    customerSection
                    productSection
                    if let template, template.designLevels.count > 1 {
                        VStack(alignment: .leading, spacing: 8) {
                            FieldLabel(text: "Design level")
                            PillSegmented(options: template.orderedDesignLevels.map(\.name), selection: $designLevelName) { $0 }
                            if let level = designLevel {
                                Text(level.example).font(.crumbCaption).foregroundStyle(Sprinkles.muted)
                            }
                        }
                    }
                    pickupSection
                    allergenSection
                    notesSection
                    photoSection
                    priceCard
                    if customer == nil {
                        MissingHint("Pick or add a customer to save this order.")
                    }
                    Button(editingOrder == nil ? "Save as quoted" : "Save changes", action: save)
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(customer == nil)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .crumbScreen()
            .navigationTitle(editingOrder == nil ? "New order" : "Edit order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).fontWeight(.black).disabled(customer == nil)
                }
            }
            .sheet(isPresented: $showCustomerPicker) { CustomerPicker(selection: $customer) }
            .sheet(isPresented: $showProductPicker) {
                ProductPicker(templates: templates) { t, s in
                    template = t; sizeID = s?.id
                    if flavor.isEmpty || !(t.flavorOptions.contains(flavor)) { flavor = t.flavorOptions.first ?? "" }
                    if !t.designLevels.contains(where: { $0.name == designLevelName }) { designLevelName = t.designLevels.first?.name ?? "" }
                }
            }
        }
        .tint(Sprinkles.accent)
        .onAppear(perform: load)
        .onChange(of: photoItems) { _, items in
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let jpeg = ImageDownscaler.jpeg(from: data) {
                        photoData.append(jpeg)
                    }
                }
                photoItems = []
            }
        }
    }

    // MARK: Sections

    private var customerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(text: "Customer")
            Button { showCustomerPicker = true } label: {
                HStack {
                    Text(customer?.name ?? "Pick or add a customer")
                        .font(.crumbBodyBold)
                        .foregroundStyle(customer == nil ? Sprinkles.muted : Sprinkles.ink)
                    Spacer()
                    Text(customer == nil ? "Choose" : "Change").font(.crumbLabelBold).foregroundStyle(Sprinkles.link)
                }
                .crumbCard(vertical: 14, horizontal: 16)
            }
            .buttonStyle(.plain)
            if let allergies = customer?.allergies, !allergies.isEmpty {
                Pill(text: "Allergies on file: \(allergies)", style: .due)
            }
        }
    }

    private var productSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(text: template?.orderLabel ?? "What they’re ordering")
            Button { showProductPicker = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(size?.name ?? template?.name ?? "Pick a product")
                            .font(.crumbBodyBold)
                            .foregroundStyle(template == nil ? Sprinkles.muted : Sprinkles.ink)
                        if let size, template?.showsServings ?? true { Text("Serves \(size.servings)").font(.crumbLabel).foregroundStyle(Sprinkles.muted) }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Sprinkles.muted)
                }
                .crumbCard(vertical: 14, horizontal: 16)
            }
            .buttonStyle(.plain)
            if template != nil {
                Stepper(value: $quantity, in: 1...99) {
                    HStack {
                        Text("How many").font(.crumbBody)
                        Spacer()
                        Text("\(quantity)").font(.crumbBodyBold)
                    }
                }
                .crumbCard(vertical: 8, horizontal: 16)
            }

            if let template, !template.flavorOptions.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(template.flavorOptions, id: \.self) { f in
                        Chip(title: f, isSelected: flavor == f) { flavor = f }
                    }
                }
            }
            if template?.hasFillings ?? true {
                CrumbTextField(placeholder: "Filling (optional)", text: $filling)
            }
        }
    }

    private var pickupSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(text: "Pickup or delivery")
            PillSegmented(options: Fulfillment.allCases, selection: $fulfillment) { $0 == .pickup ? "Pickup" : "Delivery" }
            DatePicker("Date and time", selection: $pickupDate, displayedComponents: [.date, .hourAndMinute])
                .font(.crumbBodyBold)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous).fill(Sprinkles.card).shadow(color: Sprinkles.cardShadow, radius: 0, y: 2))
            capacityNote
            if fulfillment == .delivery {
                CrumbTextField(placeholder: "Delivery address", text: $address)
                CrumbTextField(placeholder: "Delivery fee", text: $deliveryFeeText).keyboardType(.decimalPad)
            }
        }
    }

    @ViewBuilder private var capacityNote: some View {
        let warnings = planner.warnings(adding: (size?.capacityUnits ?? 1) * Decimal(quantity), on: pickupDate)
        let load = planner.dayLoad(pickupDate)
        let day = pickupDate.formatted(.dateTime.weekday(.wide))
        if let first = warnings.first {
            Pill(text: message(for: first), style: .due)
        } else if let left = load.spotsLeft {
            Pill(text: left == 1 ? "\(day) has 1 spot left" : "\(day) has \(left) spots left", style: left <= 1 ? .due : .paid)
        }
    }

    private func message(for warning: CapacityPlanner.Warning) -> String {
        switch warning {
        case .blocked: "That day is blocked off"
        case .dayFull(let limit): "Over your limit of \(limit) orders that day"
        case .weekFull(let limit): "Over your limit of \(limit) orders that week"
        case .dayUnitsFull: "Over your capacity units for that day"
        case .weekUnitsFull: "Over your capacity units for that week"
        }
    }

    private var allergenSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(text: "Allergens")
            FlowLayout(spacing: 8) {
                ForEach(Allergen.allCases) { a in
                    ToggleChip(title: a.rawValue, isOn: Binding(
                        get: { allergens.contains(a.rawValue) },
                        set: { if $0 { allergens.insert(a.rawValue) } else { allergens.remove(a.rawValue) } }
                    ))
                }
            }
        }
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(text: "Design notes")
            CrumbTextField(placeholder: "Colors, lettering, theme, packaging…", text: $designNotes, axis: .vertical)
            FieldLabel(text: "Private notes")
            CrumbTextField(placeholder: "Only you see these", text: $internalNotes, axis: .vertical)
        }
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(text: "Inspiration photos")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(photoData.enumerated()), id: \.offset) { _, data in
                        if let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    if photoData.count + existingPhotoCount < 6 {
                        PhotosPicker(selection: $photoItems, maxSelectionCount: 6 - photoData.count - existingPhotoCount, matching: .images) {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Sprinkles.outline, style: StrokeStyle(lineWidth: 2, dash: [6]))
                                .frame(width: 72, height: 72)
                                .overlay(Image(systemName: "plus").foregroundStyle(Sprinkles.accent))
                        }
                        .accessibilityLabel("Add photos")
                    }
                }
            }
        }
    }

    private var existingPhotoCount: Int { editingOrder?.photos.count ?? 0 }

    private var priceCard: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Price").font(.crumbBody)
                Spacer()
                if overridePrice {
                    TextField("0", text: $priceOverrideText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.bigNumber(28))
                        .padding(.horizontal, 12)
                        .frame(maxWidth: 160, minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Sprinkles.track))
                } else {
                    Text(Money.format(price)).font(.bigNumber(28))
                }
            }
            if quantity > 1, !overridePrice, let each = breakdown?.price {
                HStack {
                    Text("\(quantity) × \(Money.format(each))").font(.crumbLabel)
                    Spacer()
                }
            }
            HStack {
                // Tap to change the deposit for this order (the default is in Settings › Deposits).
                Menu {
                    ForEach([0, 25, 30, 50, 75, 100], id: \.self) { pct in
                        Button(pct == 0 ? "No deposit" : "\(pct)%") { depositPct = Decimal(pct) / 100 }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(depositPct == 0 ? "No deposit" : "Deposit \(NSDecimalNumber(decimal: depositPct * 100).intValue)%")
                        Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold))
                    }
                    .font(.crumbBodyBold)
                    .foregroundStyle(Sprinkles.onMint)
                }
                .accessibilityHint("Changes the deposit for this order")
                Spacer()
                Text(Money.format(deposit)).font(.crumbBodyBold)
            }
            if let b = breakdown, !overridePrice, b.laborHours > 0 {
                HStack {
                    Text("Pays you").font(.crumbLabel)
                    Spacer()
                    let profit = (b.price - b.cost) * Decimal(quantity)
                    Text("\(Money.format(b.hourlyRate))/hr\(profit > 0 ? " + \(Money.format(profit)) profit" : "")").font(.crumbLabelBold)
                }
            }
            Toggle("Set my own price", isOn: $overridePrice.animation())
                .font(.crumbLabelBold)
                .tint(Sprinkles.onMint)
                .onChange(of: overridePrice) { _, on in if on && priceOverrideText.isEmpty { priceOverrideText = "\((breakdown?.price ?? 0) * Decimal(quantity))" } }
        }
        .foregroundStyle(Sprinkles.onMint)
        .crumbCard(fill: Sprinkles.mint, shadow: false)
    }

    // MARK: Load / save

    private func load() {
        guard !loaded else { return }
        loaded = true
        depositPct = bakery?.depositPctDefault ?? 0.5
        if case .new = mode {
            template = templates.first
            sizeID = template?.orderedSizes.first?.id
            flavor = template?.flavorOptions.first ?? ""
            designLevelName = template?.orderedDesignLevels.first?.name ?? "Simple"
            return
        }
        let source: Order
        switch mode {
        case .edit(let o), .duplicate(let o): source = o
        case .new: return
        }
        customer = source.customer
        let item = source.items.first
        template = item?.product ?? templates.first
        sizeID = template?.sizeOptions.first { $0.name == item?.options.sizeName }?.id
        designLevelName = item?.options.designLevel ?? template?.orderedDesignLevels.first?.name ?? "Simple"
        quantity = max(1, item?.qty ?? 1)
        flavor = source.flavors
        filling = source.fillings
        designNotes = source.designNotes
        internalNotes = source.internalNotes
        fulfillment = source.fulfillment
        address = source.address
        deliveryFeeText = source.deliveryFee > 0 ? "\(source.deliveryFee)" : ""
        allergens = Set(source.allergens)
        if case .edit = mode {
            pickupDate = source.pickupAt
            if source.depositDue > 0, source.priceTotal > 0 { depositPct = source.depositDue / source.priceTotal }
        }
        // Keep a hand-set price if it differs from what the engine suggests today.
        if let suggested = breakdown?.price, suggested * Decimal(quantity) != source.priceTotal, source.priceTotal > 0 {
            overridePrice = true
            priceOverrideText = "\(source.priceTotal)"
        }
    }

    private func save() {
        guard let customer else { return }
        let order: Order
        if let existing = editingOrder {
            order = existing
        } else {
            order = Order(customer: customer, status: .quoted, pickupAt: pickupDate)
            context.insert(order)
            Telemetry.track(.orderCreated, ["duplicate": { if case .duplicate = mode { return true } else { return false } }(),
                                            "suggested_price": !overridePrice, "photos": photoData.count])
        }
        order.customer = customer
        order.pickupAt = pickupDate
        order.title = [quantity > 1 ? "\(quantity) ×" : nil, size?.name ?? template?.name, flavor.isEmpty ? nil : flavor.lowercased()]
            .compactMap { $0 }.joined(separator: " ")
        order.servings = (template?.showsServings ?? true) ? size?.servings : nil
        order.flavors = flavor
        order.fillings = (template?.hasFillings ?? true) ? filling : ""
        order.designNotes = designNotes
        order.internalNotes = internalNotes
        order.fulfillment = fulfillment
        order.address = address
        order.deliveryFee = Decimal(string: deliveryFeeText, locale: .current) ?? 0
        order.allergens = Allergen.allCases.map(\.rawValue).filter(allergens.contains)
        order.priceTotal = price
        order.depositDue = deposit
        order.capacityUnits = (size?.capacityUnits ?? 1) * Decimal(quantity)

        let options = OrderItemOptions(sizeName: size?.name, servings: size?.servings, flavor: flavor, filling: filling, designLevel: designLevelName)
        if let item = order.items.first {
            item.product = template; item.options = options; item.qty = quantity; item.unitPrice = price / Decimal(quantity)
        } else {
            order.items.append(OrderItem(product: template, options: options, qty: quantity, unitPrice: price / Decimal(quantity)))
        }
        if let breakdown, !overridePrice {
            order.quoteSnapshot = try? JSONEncoder().encode(QuoteSnapshot(breakdown: breakdown, options: options))
        }
        for data in photoData {
            order.photos.append(OrderPhoto(kind: .inspiration, imageData: data))
        }
        order.touch()
        try? context.save()
        let bakery = self.bakery
        Task {
            await ReminderScheduler.requestAuthorization() // the system asks only once, on the first saved order
            ReminderScheduler.reschedule(for: order, bakery: bakery)
        }
        dismiss()
    }
}

/// What the price was built from, stored with the order (orders.quote_snapshot).
struct QuoteSnapshot: Codable {
    var ingredientCost: Decimal
    var packagingCost: Decimal
    var overheadPerOrder: Decimal
    var laborHours: Decimal
    var hourlyRate: Decimal
    var marginPct: Decimal
    var price: Decimal
    var options: OrderItemOptions
    var createdAt = Date.now

    init(breakdown b: PricingEngine.Breakdown, options: OrderItemOptions) {
        ingredientCost = b.ingredientCost
        packagingCost = b.packagingCost
        overheadPerOrder = b.overheadPerOrder
        laborHours = b.laborHours
        hourlyRate = b.hourlyRate
        marginPct = b.marginPct
        price = b.price
        self.options = options
    }
}

// MARK: - Pickers

struct CustomerPicker: View {
    @Binding var selection: Customer?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Customer.name) private var customers: [Customer]
    @State private var search = ""
    @State private var newName = ""
    @State private var newPhone = ""
    @State private var showContacts = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showContacts = true
                    } label: {
                        Label("Pick from Contacts", systemImage: "person.crop.circle.badge.plus")
                            .font(.crumbBodyBold)
                    }
                }
                Section("New customer") {
                    TextField("Name", text: $newName).textContentType(.name)
                    TextField("Phone (optional)", text: $newPhone).keyboardType(.phonePad)
                    Button("Add customer") {
                        let c = Customer(name: newName.trimmingCharacters(in: .whitespaces), phone: newPhone)
                        context.insert(c)
                        selection = c
                        dismiss()
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    if newName.trimmingCharacters(in: .whitespaces).isEmpty && !newPhone.isEmpty {
                        MissingHint("Add a name to add this customer.")
                    }
                }
                Section("Your customers") {
                    ForEach(filtered) { c in
                        Button {
                            selection = c
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(c.name).font(.crumbBodyBold).foregroundStyle(Sprinkles.ink)
                                    if !c.phone.isEmpty { Text(c.phone).font(.crumbLabel).foregroundStyle(Sprinkles.muted) }
                                }
                                Spacer()
                                if selection?.id == c.id { Image(systemName: "checkmark").foregroundStyle(Sprinkles.accent) }
                            }
                        }
                    }
                }
            }
            .searchable(text: $search)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Sprinkles.background)
            .font(.crumbBody)
            .navigationTitle("Customer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .contactPicker(isPresented: $showContacts, onPick: useContact)
        }
    }

    private var filtered: [Customer] {
        search.isEmpty ? customers : customers.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    /// Reuses an existing customer with the same phone number (or exact name), else creates one.
    private func useContact(_ picked: PickedContact) {
        let digits = Customer.digits(picked.phone)
        let match = customers.first { c in
            (!digits.isEmpty && Customer.digits(c.phone).hasSuffix(String(digits.suffix(10))))
            || c.name.caseInsensitiveCompare(picked.name) == .orderedSame
        }
        let customer = match ?? {
            let c = Customer(name: picked.name)
            context.insert(c)
            return c
        }()
        if customer.phone.isEmpty { customer.phone = picked.phone }
        if customer.email.isEmpty { customer.email = picked.email }
        if customer.birthday == nil { customer.birthday = picked.birthday }
        customer.updatedAt = .now
        customer.needsSync = true
        try? context.save()
        BirthdayReminders.reschedule(customers: customers + (match == nil ? [customer] : []))
        selection = customer
        dismiss()
    }
}

struct ProductPicker: View {
    let templates: [ProductTemplate]
    var onPick: (ProductTemplate, SizeOption?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var newProduct: ProductTemplate?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // Selling something new? Set it up without leaving the order.
                    Button {
                        let t = ProductTemplate(name: "", sizeOptions: [SizeOption(name: "Standard", servings: 12, batchMultiplier: 1, laborHours: 2)])
                        context.insert(t)
                        newProduct = t
                    } label: {
                        Label("New product", systemImage: "plus.circle.fill").font(.crumbBodyBold).foregroundStyle(Sprinkles.link)
                    }
                } footer: {
                    if shown.isEmpty { Text("You haven’t set up any products yet. Add one and it’s priced for you.") }
                }
                ForEach(shown) { t in
                    Section(t.name) {
                        if t.sizeOptions.isEmpty {
                            row(t, nil, title: t.name, detail: nil)
                        }
                        ForEach(t.orderedSizes) { s in
                            row(t, s, title: s.name, detail: t.showsServings ? "Serves \(s.servings)" : nil)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Sprinkles.background)
            .font(.crumbBody)
            .navigationTitle("Product")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .sheet(item: $newProduct) { t in
                ProductEditor(template: t, isNew: true) { added in
                    if added {
                        onPick(t, t.orderedSizes.first)
                        dismiss()
                    }
                }
                .interactiveDismissDisabled()
            }
        }
    }

    /// Saved products only: not the one being set up, nor one just deleted.
    private var shown: [ProductTemplate] {
        templates.filter { $0.isAlive && $0.id != newProduct?.id && !$0.name.isEmpty }
    }

    private func row(_ t: ProductTemplate, _ s: SizeOption?, title: String, detail: String?) -> some View {
        Button {
            onPick(t, s)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.crumbBodyBold).foregroundStyle(Sprinkles.ink)
                if let detail { Text(detail).font(.crumbLabel).foregroundStyle(Sprinkles.muted) }
            }
        }
    }
}


extension ProductTemplate {
    /// Section heading on the new-order screen, so a loaf isn't filed under "Cake".
    var orderLabel: String {
        switch category {
        case "cake": "Cake"
        case "cookies": "Cookies"
        case "cupcakes": "Cupcakes"
        case "bread": "Bread"
        case "boxes": "Dessert box"
        case "pies": "Pie or tart"
        case "pastries": "Pastries"
        case "treats": "Treats"
        default: "What they’re ordering"
        }
    }
    /// "Serves 12" makes sense for a cake, not for "1 loaf" or "Dozen".
    var showsServings: Bool { ["cake", "cupcakes", "boxes", "pies"].contains(category) || (category == "other" && asksServings) }
    /// Only cakes and cupcakes get a filling.
    var hasFillings: Bool { ["cake", "cupcakes", "pies"].contains(category) || (category == "other" && asksFilling) }
}
