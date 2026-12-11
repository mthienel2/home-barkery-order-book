import SwiftUI
import SwiftData

/// Pricing tab: product templates (suggested price and hourly wage), recipes and ingredients
/// (the costing library), plus business rates.
struct PricingScreen: View {
    enum PricingSection: String, CaseIterable { case products = "Products", recipes = "Recipes", ingredients = "Ingredients" }

    @Query(sort: \ProductTemplate.name) private var templates: [ProductTemplate]
    @Query private var bakeries: [Bakery]
    @Environment(\.modelContext) private var context
    @Environment(\.isReadOnly) private var isReadOnly
    @State private var showRates = false
    @State private var section: PricingSection = .products
    @State private var pendingDelete: ProductTemplate?
    @State private var newProduct: ProductTemplate?
    @State private var path: [ProductTemplate] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: "Pricing", subtitle: ratesSubtitle) {
                        Button("Rates") { showRates = true }
                            .buttonStyle(CompactAccentButtonStyle())
                            .disabled(isReadOnly)
                    }
                    VStack(spacing: 10) {
                        PillSegmented(options: PricingSection.allCases, selection: $section) { $0.rawValue }
                            .padding(.bottom, 4)
                        switch section {
                        case .products:
                            ForEach(templates) { t in
                                NavigationLink(value: t) { ProductPriceRow(template: t, bakery: bakeries.first) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        if !isReadOnly {
                                            Button("Delete product", systemImage: "trash", role: .destructive) {
                                                pendingDelete = t
                                            }
                                        }
                                    }
                            }
                            Button("+ Add product", action: addProduct)
                                .buttonStyle(SecondaryButtonStyle())
                                .disabled(isReadOnly)
                        case .recipes:
                            RecipesList()
                        case .ingredients:
                            IngredientsList()
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .crumbScreen()
            .navigationDestination(for: ProductTemplate.self) { ProductPricingView(template: $0) }
            .toolbar(.hidden, for: .navigationBar)
            .alert(
                "Delete \(pendingDelete?.name ?? "product")?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
            ) {
                Button("Cancel", role: .cancel) { pendingDelete = nil }
                Button("Delete product", role: .destructive) {
                    if let t = pendingDelete { SafeDelete.afterClosing { ProductTemplate.delete(t, in: context) } }
                    pendingDelete = nil
                }
            } message: {
                Text("Orders you already took for it keep their details and price.")
            }
            .sheet(item: $newProduct) { t in
                ProductEditor(template: t, isNew: true) { added in
                    if added { path.append(t) }   // land on its price once it's set up
                }
                .interactiveDismissDisabled()
            }
            .sheet(isPresented: $showRates) {
                if let bakery = bakeries.first { RatesSheet(bakery: bakery).presentationDetents([.medium, .large]) }
            }
        }
    }

    private var ratesSubtitle: String {
        guard let b = bakeries.first else { return "" }
        return "\(Money.format(b.hourlyRate))/hr · \(NSDecimalNumber(decimal: b.marginPct * 100).intValue)% margin · \(Money.format(b.overheadPerOrder)) overhead"
    }

    /// Opens the editor on a fresh product; it's only kept if they tap Add.
    private func addProduct() {
        let t = ProductTemplate(name: "", sizeOptions: [SizeOption(name: "Standard", servings: 12, batchMultiplier: 1, laborHours: 2)])
        context.insert(t)
        newProduct = t
    }
}

private struct ProductPriceRow: View {
    let template: ProductTemplate
    let bakery: Bakery?

    var body: some View {
        // Deleted while still on screen (closing animation, list refresh): draw nothing.
        if template.isAlive { content } else { Color.clear }
    }

    @ViewBuilder private var content: some View {
        let size = template.orderedSizes.first
        let breakdown = bakery.map { PricingEngine.price(template.pricingInput(size: size, designLevel: template.orderedDesignLevels.first, bakery: $0)) }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(template.name).font(.crumbBodyBold)
                Text("\(template.sizeOptions.count) \(template.sizeOptions.count == 1 ? "size" : "sizes") · from \(size?.name ?? "—")")
                    .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            }
            Spacer()
            if let breakdown {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Money.format(breakdown.price)).font(.nunito(18, .black))
                    if let wage = breakdown.effectiveHourly {
                        Pill(text: "\(Money.format(wage))/hr", style: .mint)
                    }
                }
            }
        }
        .foregroundStyle(Sprinkles.ink)
        .crumbCard(vertical: 14, horizontal: 16)
    }
}

/// Mockup: project/AppPricing.dc.html — design level, cost breakdown, suggested price and hourly wage.
struct ProductPricingView: View {
    @Bindable var template: ProductTemplate
    @Environment(\.isReadOnly) private var isReadOnly
    @Query private var bakeries: [Bakery]
    @Environment(\.modelContext) private var context
    @State private var sizeID: UUID?
    @State private var levelName = ""
    @State private var showEditor = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    private var size: SizeOption? { template.sizeOptions.first { $0.id == sizeID } ?? template.orderedSizes.first }
    private var level: DesignLevelOption? { template.designLevels.first { $0.name == levelName } ?? template.orderedDesignLevels.first }

    var body: some View {
        // Deleted while still on screen (closing animation, list refresh): draw nothing.
        if template.isAlive { content } else { Color.clear }
    }

    @ViewBuilder private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(size?.name ?? template.name).font(.screenTitle).accessibilityAddTraits(.isHeader)
                    Text("Pricing › \(template.name)").font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                }
                if template.sizeOptions.count > 1 {
                    FlowLayout(spacing: 8) {
                        ForEach(template.orderedSizes) { s in
                            Chip(title: s.name, isSelected: s.id == size?.id) { sizeID = s.id }
                        }
                    }
                }
                if template.designLevels.count > 1 {
                    FieldLabel(text: "Design level")
                    PillSegmented(options: template.orderedDesignLevels.map(\.name), selection: $levelName) { $0 }
                    if let level {
                        let extra = level.extraHours > 0 ? "Adds \(level.extraHours.formatted()) h of decorating" : "No extra decorating time"
                        Text("\(level.example.isEmpty ? "" : level.example + ". ")\(extra). Change levels in Edit product.")
                            .font(.crumbLabel)
                            .foregroundStyle(Sprinkles.muted)
                    }
                }
                if let bakery = bakeries.first {
                    let b = PricingEngine.price(template.pricingInput(size: size, designLevel: level, bakery: bakery))
                    breakdownCard(b)
                    resultCard(b)
                }
                Button("Edit product") { showEditor = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isReadOnly)
                Button("Delete product", role: .destructive) { confirmDelete = true }
                    .font(.crumbBodyBold)
                    .foregroundStyle(Sprinkles.danger)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                    .disabled(isReadOnly)
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .crumbScreen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Sprinkles.background, for: .navigationBar)
        .onAppear { if levelName.isEmpty { levelName = template.orderedDesignLevels.first?.name ?? "" } }
        .sheet(isPresented: $showEditor) { ProductEditor(template: template) }
        .alert("Delete \(template.name)?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete product", role: .destructive) {
                let t = template
                SafeDelete.afterClosing(dismiss) { ProductTemplate.delete(t, in: context) }
            }
        } message: {
            Text("Orders you already took for it keep their details and price.")
        }
    }

    private func breakdownCard(_ b: PricingEngine.Breakdown) -> some View {
        VStack(spacing: 12) {
            DetailRow(label: "Ingredients", value: Money.format(b.ingredientCost, cents: true))
            DetailRow(label: "Packaging", value: Money.format(b.packagingCost, cents: true))
            DetailRow(label: "Overhead", value: Money.format(b.overheadPerOrder, cents: true))
            DetailRow(label: "Labor · \(b.laborHours.formatted()) h at \(Money.format(b.hourlyRate))", value: Money.format(b.laborCost, cents: true))
            CrumbDivider()
            DetailRow(label: "Cost", value: Money.format(b.cost, cents: true))
            DetailRow(label: "Margin · \(NSDecimalNumber(decimal: b.marginPct * 100).intValue)%", value: "+\(Money.format(b.marginAmount, cents: true))")
        }
        .crumbCard()
    }

    private func resultCard(_ b: PricingEngine.Breakdown) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Suggested price").font(.crumbLabel)
                Text(Money.format(b.price)).font(.bigNumber(40))
            }
            Spacer()
            if b.laborHours > 0 {
                // Their rate, with the margin shown as profit on top (not folded into wages).
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Pays you").font(.crumbLabel)
                    Text("\(Money.format(b.hourlyRate))/hr").font(.bigNumber(28))
                    if b.price - b.cost > 0 {
                        Text("+ \(Money.format(b.price - b.cost)) profit").font(.crumbLabelBold)
                    }
                }
            }
        }
        .foregroundStyle(Sprinkles.onMint)
        .crumbCard(padding: 20, fill: Sprinkles.mint, shadow: false)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Editors

struct RatesSheet: View {
    @Environment(\.isReadOnly) private var isReadOnly
    @Bindable var bakery: Bakery
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DecimalField(title: "Hourly rate", prefix: "$", suffix: "/hr", value: $bakery.hourlyRate)
                    PercentField(title: "Target margin", value: $bakery.marginPct)
                    DecimalField(title: "Overhead per order", prefix: "$", value: $bakery.overheadPerOrder)
                    DecimalField(title: "Round prices to", prefix: "$", value: $bakery.roundingStep)
                } footer: {
                    FieldHints([
                        ("Hourly rate", "What you pay yourself for each hands-on hour."),
                        ("Target margin", "Profit on top of all your costs, for the business: new pans, slow weeks, growth."),
                        ("Overhead per order", "A flat amount for the hidden costs: oven power, card fees, gas for deliveries, wear on tools."),
                        ("Round prices to", "Keeps prices tidy. With $5, $73 becomes $75."),
                        ("How it adds up", "(ingredients + packaging + overhead + hours × rate) + margin, then rounded."),
                    ])
                }
            }
            .disabled(isReadOnly)
            .font(.crumbBody)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Sprinkles.background)
            .navigationTitle("Rates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { bakery.updatedAt = .now; bakery.needsSync = true; dismiss() }
                }
            }
        }
    }
}

struct ProductEditor: View {
    @Environment(\.isReadOnly) private var isReadOnly
    @Bindable var template: ProductTemplate
    /// A product that doesn't exist yet: title "New product", Cancel throws it away, Add keeps it.
    var isNew = false
    var onFinish: (Bool) -> Void = { _ in }
    @FocusState private var nameFocused: Bool
    @Query(sort: \Recipe.name) private var recipes: [Recipe]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    var body: some View {
        // Deleted while still on screen (closing animation, list refresh): draw nothing.
        if template.isAlive { content } else { Color.clear }
    }

    @ViewBuilder private var content: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (e.g. Sourdough loaf)", text: $template.name)
                        .focused($nameFocused)
                    Picker("Type", selection: $template.category) {
                        ForEach(ProductTemplate.categories, id: \.id) { c in Text(c.title).tag(c.id) }
                    }
                    Picker("Recipe", selection: $template.recipe) {
                        Text("None (type a cost)").tag(Recipe?.none)
                        ForEach(recipes) { r in
                            Text("\(r.name) · \(Money.format(r.batchCost, cents: true))").tag(Recipe?.some(r))
                        }
                    }
                    if template.recipe == nil {
                        DecimalField(title: "Ingredients per batch", prefix: "$", value: $template.manualIngredientCost)
                    }
                    DecimalField(title: "Packaging", prefix: "$", value: $template.packagingCost)
                } header: { Text("Product") } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if isNew && template.name.trimmingCharacters(in: .whitespaces).isEmpty {
                            MissingHint("Name your product to add it.")
                        }
                        FieldHints([
                            ("Type", "Decides what the order form asks for, like servings or a filling."),
                            ("Recipe", template.recipe == nil
                                ? "Optional. Link one from Pricing › Recipes and the ingredient cost follows your real prices. Or just type what one batch costs below."
                                : "Ingredient cost comes from this recipe, times the recipe batches for each size."),
                            ("Packaging", "Box, cake board, bag, ribbon: what goes out with each order."),
                        ])
                    }
                }
                Section {
                    ForEach($template.sizeOptions) { $size in
                        VStack(alignment: .leading) {
                            HStack {
                                TextField("Size name (e.g. 8″ round, Dozen, Loaf)", text: $size.name).font(.crumbBodyBold)
                                if template.sizeOptions.count > 1 {
                                    Button(role: .destructive) {
                                        let id = size.id
                                        template.sizeOptions.removeAll { $0.id == id }
                                    } label: {
                                        Image(systemName: "minus.circle.fill").foregroundStyle(Sprinkles.danger)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Remove \(size.name)")
                                }
                            }
                            if template.showsServings {
                                Stepper("Serves \(size.servings)", value: $size.servings, in: 1...300)
                            }
                            DecimalField(title: "Recipe batches", suffix: "×", value: $size.batchMultiplier)
                            DecimalField(title: "Hands-on hours", suffix: "h", value: $size.laborHours)
                            DecimalField(title: "Capacity units", value: $size.capacityUnits)
                        }
                    }
                    .onDelete { template.sizeOptions.remove(atOffsets: $0) }
                    Button("Add size") {
                        template.sizeOptions.append(SizeOption(name: "New size", servings: 12, batchMultiplier: 1, laborHours: template.baseLaborHours))
                    }
                } header: { Text("Sizes") } footer: {
                    FieldHints([
                        ("Sizes", "Each way you sell this, like 6″ and 8″, or a dozen. Most products need just one. For several of the same thing, use the quantity on the order instead."),
                        ("Recipe batches", "How many times you make the recipe (or the ingredients above) for this size. If one batch makes an 8″ layer, an 8″ two-layer cake is 2."),
                        ("Hands-on hours", "Your working time for this size, not rising or baking. Decorating is added by the design level."),
                        ("Capacity units", "How much of your day it takes, for the limits in Settings › Capacity. A regular cake is 1, a two-tier 2, a dozen cookies 0.5. Leave it at 1 if you don’t use limits."),
                    ])
                }
                Section {
                    ForEach($template.designLevels) { $level in
                        HStack {
                            TextField("Level", text: $level.name)
                            NumberBox(value: Binding(get: { $level.wrappedValue.extraHours }, set: { $level.wrappedValue.extraHours = $0 ?? 0 }), prefix: "+", suffix: "h", minWidth: 80)
                            if template.designLevels.count > 1 {
                                Button(role: .destructive) {
                                    let id = level.id
                                    template.designLevels.removeAll { $0.id == id }
                                } label: {
                                    Image(systemName: "minus.circle.fill").foregroundStyle(Sprinkles.danger)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(level.name)")
                            }
                        }
                    }
                    Button("Add design level") {
                        template.designLevels.append(DesignLevelOption(name: "New level", example: "", extraHours: 0))
                    }
                } header: { Text("Design levels") } footer: {
                    FieldHints([
                        ("Design levels", "How fancy the decorating is. Each adds extra hours, charged at your hourly rate, and you pick one on each order. Keep one level at +0 h for plain orders."),
                    ])
                }
                Section {
                    TextField("e.g. Vanilla, Chocolate, Lemon", text: Binding(
                        get: { template.flavorOptions.joined(separator: ", ") },
                        set: { template.flavorOptions = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                    ))
                } header: { Text("Flavors") } footer: {
                    FieldHints([("Flavors", "Separate with commas. They show up as quick picks when you take an order.")])
                }
            }
            .disabled(isReadOnly)
            .font(.crumbBody)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Sprinkles.background)
            .navigationTitle(isNew ? "New product" : "Edit product")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isNew {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            let t = template
                            onFinish(false)
                            SafeDelete.afterClosing(dismiss) { ProductTemplate.delete(t, in: context) }
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Done") {
                        if template.name.trimmingCharacters(in: .whitespaces).isEmpty { template.name = "New product" }
                        template.updatedAt = .now
                        template.needsSync = true
                        try? context.save()
                        dismiss()
                        onFinish(true)
                    }
                    .disabled(isNew && template.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { if isNew { nameFocused = true } }
        }
    }
}

extension ProductTemplate {
    /// Design levels cheapest first (Simple → Detailed → Elaborate). SwiftData doesn't keep the
    /// order of arrays like these, so screens sort instead of trusting the stored order.
    var orderedDesignLevels: [DesignLevelOption] {
        designLevels.sorted { ($0.extraHours, $0.name) < ($1.extraHours, $1.name) }
    }
    /// Sizes smallest first, for the same reason.
    var orderedSizes: [SizeOption] {
        sizeOptions.sorted { ($0.batchMultiplier, $0.laborHours, $0.name) < ($1.batchMultiplier, $1.laborHours, $1.name) }
    }

    /// Product types the editor offers; they decide the order form's heading, servings and filling.
    static let categories: [(id: String, title: String)] = [
        ("cake", "Cake"), ("cupcakes", "Cupcakes"), ("cookies", "Cookies"),
        ("bread", "Bread"), ("boxes", "Dessert box"), ("other", "Other"),
    ]

    /// Removes the product here and, on the next sync, from Supabase. Orders keep their own copy of
    /// size, flavor and price; the server just clears their link to the product.
    static func delete(_ template: ProductTemplate, in context: ModelContext) {
        context.insert(PendingDeletion(table: "products", rowID: template.id))
        context.delete(template)
        try? context.save()
    }
}
