import SwiftUI
import SwiftData

/// New / edit product, as three plain questions with a live price (design: "Crumblebake new
/// product" canvas). Everything else (more sizes, decorating levels, flavors) sits behind
/// More options. "Recipe batches" only shows when a recipe is linked, and capacity units only
/// for bakers who set unit limits in Settings › Capacity.
struct ProductEditor: View {
    @Bindable var template: ProductTemplate
    /// A product that doesn't exist yet: title "New product", Cancel throws it away, Add keeps it.
    var isNew = false
    var onFinish: (Bool) -> Void = { _ in }

    @Environment(\.isReadOnly) private var isReadOnly
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Recipe.name) private var recipes: [Recipe]
    @Query private var bakeries: [Bakery]
    @Query private var capacityRules: [CapacityRule]

    @FocusState private var nameFocused: Bool
    @State private var showMore = false
    @State private var sizeOrder: [UUID] = []     // stable on-screen order (SwiftData shuffles arrays)
    @State private var levelsTouched = false
    @State private var newFlavor = ""
    @State private var newRecipe: Recipe?

    var body: some View {
        // Deleted while still on screen (closing animation): draw nothing.
        if template.isAlive { content } else { Color.clear }
    }

    // MARK: Layout

    private var content: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    nameQuestion
                    costQuestion
                    timeQuestion
                    priceCard
                    moreOptions
                    if isNew && trimmedName.isEmpty {
                        MissingHint("Give it a name to add it.")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .crumbScreen()
            .disabled(isReadOnly)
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
                    Button(isNew ? "Add" : "Done", action: finish)
                        .fontWeight(.black)
                        .disabled(isNew && trimmedName.isEmpty)
                }
            }
            .onAppear(perform: prepare)
            .sheet(item: $newRecipe) { r in
                NavigationStack {
                    RecipeEditor(recipe: r, isNew: true) { added in useRecipe(added) }
                }
                .interactiveDismissDisabled()
            }
        }
    }

    /// A clear way in to recipes: pick one you've built, or build one now and link it.
    private var recipeChooser: some View {
        Menu {
            if !recipes.isEmpty {
                Section("Your recipes") {
                    ForEach(recipes) { r in
                        Button("\(r.name) · \(Money.format(r.batchCost, cents: true)) a batch") { useRecipe(r) }
                    }
                }
            }
            Button("Build a new recipe", systemImage: "plus") {
                let r = Recipe(name: "", yieldNote: "")
                context.insert(r)
                newRecipe = r
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "book.pages").font(.title3).foregroundStyle(Sprinkles.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipes.isEmpty ? "Cost it from a recipe" : "Use one of your recipes").font(.crumbBodyBold)
                    Text(recipes.isEmpty
                         ? "Add your ingredients once and the cost stays up to date."
                         : "\(recipes.count) saved · the cost follows your ingredient prices")
                        .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Sprinkles.muted)
            }
            .foregroundStyle(Sprinkles.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 60)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Sprinkles.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Sprinkles.cardShadow, lineWidth: 1.5))
        }
    }

    // MARK: 1 · Name and kind

    private var nameQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionHeader(number: 1, title: "What do you call it?")
            CrumbTextField(placeholder: "e.g. Vanilla birthday cake", text: $template.name)
                .focused($nameFocused)
            FieldLabel(text: "What kind is it?")
            FlowLayout(spacing: 8) {
                ForEach(ProductTemplate.categories, id: \.id) { c in
                    Chip(title: c.title, isSelected: template.category == c.id) { setCategory(c.id) }
                }
            }
            if template.category == "other" {
                VStack(spacing: 4) {
                    Toggle("Ask how many it serves", isOn: $template.asksServings)
                    Toggle("Ask for a filling", isOn: $template.asksFilling)
                }
                .font(.crumbBody)
                .tint(Sprinkles.accent)
                .crumbCard(vertical: 8, horizontal: 16)
                Text("Choose what the order form asks for this product.").font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            }
        }
    }

    // MARK: 2 · Cost

    private var costQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionHeader(number: 2, title: "What does one cost you to make?",
                           helper: template.recipe == nil
                               ? "Your best guess is fine. You can fine-tune it later."
                               : "Using your recipe, so ingredient prices stay up to date on their own.")
            if let recipe = template.recipe {
                recipeCard(recipe)
                MoneyQuestionField(label: "Packaging", hint: "Box, board, ribbon", value: $template.packagingCost)
                Button("Type a cost instead") { template.recipe = nil }
                    .font(.crumbBodyBold).foregroundStyle(Sprinkles.link)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    MoneyQuestionField(label: "Ingredients", value: Binding(
                        get: { template.manualIngredientCost },
                        set: { template.manualIngredientCost = $0 }
                    ))
                    MoneyQuestionField(label: "Packaging", hint: "Box, board, ribbon", value: $template.packagingCost)
                }
                recipeChooser
            }
        }
    }

    private func recipeCard(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recipe").font(.crumbLabelBold).foregroundStyle(Sprinkles.muted)
                    Text(recipe.name).font(.nunito(17, .black))
                    Text("\(Money.format(recipe.batchCost, cents: true)) a batch\(recipe.yieldNote.isEmpty ? "" : " · makes \(recipe.yieldNote.lowercased())")")
                        .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                }
                Spacer()
                Menu {
                    ForEach(recipes) { r in Button(r.name) { useRecipe(r) } }
                } label: {
                    Text("Change").font(.crumbBodyBold).foregroundStyle(Sprinkles.link)
                }
            }
            CrumbDivider()
            if let id = orderedSizeIDs.first {
                let main = sizeBinding(id)
                BatchesStepper(title: "Batches for one", helper: "Two layers? That’s 2.", value: main.batchMultiplier)
                HStack {
                    Text("Ingredients for one")
                    Spacer()
                    Text(Money.format(recipe.batchCost * main.wrappedValue.batchMultiplier, cents: true))
                }
                .font(.crumbBodyBold)
                .foregroundStyle(Sprinkles.onMint)
            }
        }
        .crumbCard()
    }

    // MARK: 3 · Time

    private var timeQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionHeader(number: 3, title: "How long are your hands on it?",
                           helper: "Only the time you’re working, not rising, baking or cooling.")
            if let id = orderedSizeIDs.first {
                HoursSlider(hours: sizeBinding(id).laborHours)
            }
        }
    }

    // MARK: Price

    @ViewBuilder private var priceCard: some View {
        if let bakery = bakeries.first, let size = primarySize {
            let b = PricingEngine.price(template.pricingInput(size: size, designLevel: template.orderedDesignLevels.first, bakery: bakery))
            let hasCosts = template.batchCost > 0 || template.packagingCost > 0
            VStack(alignment: .leading, spacing: 8) {
                if hasCosts || isNew == false {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Suggested price").font(.crumbLabel)
                            Text(Money.format(b.price)).font(.bigNumber(44))
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Pays you").font(.crumbLabel)
                            Text("\(Money.format(b.hourlyRate))/hr").font(.bigNumber(24))
                            if b.price - b.cost > 0 {
                                Text("+ \(Money.format(b.price - b.cost)) profit").font(.crumbLabelBold)
                            }
                        }
                    }
                    Text(working(b))
                        .font(.crumbCaption)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Suggested price").font(.crumbLabel)
                    Text("$—").font(.bigNumber(40)).opacity(0.45)
                    Text("Fill in the questions above and your price shows up here.").font(.crumbLabelBold)
                }
            }
            .foregroundStyle(Sprinkles.onMint)
            .crumbCard(padding: 20, fill: Sprinkles.mint, shadow: false)
            .accessibilityElement(children: .combine)
        }
    }

    private func working(_ b: PricingEngine.Breakdown) -> String {
        let pct = NSDecimalNumber(decimal: b.marginPct * 100).intValue
        var parts = ["\(Money.format(b.ingredientCost, cents: true)) ingredients"]
        if b.packagingCost > 0 { parts.append("\(Money.format(b.packagingCost, cents: true)) packaging") }
        if b.overheadPerOrder > 0 { parts.append("\(Money.format(b.overheadPerOrder)) overhead") }
        parts.append("\(b.laborHours.formatted()) h at \(Money.format(b.hourlyRate))/hr")
        return parts.joined(separator: " + ") + ", plus \(pct)% profit, rounded. Your rates live in Pricing › Rates."
    }

    // MARK: More options

    private var moreOptions: some View {
        VStack(alignment: .leading, spacing: 22) {
            Button {
                withAnimation(.snappy) { showMore.toggle() }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("More options").font(.nunito(16, .black))
                        Text("Sizes, decorating levels, flavors").font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                    }
                    Spacer()
                    Image(systemName: showMore ? "chevron.up" : "chevron.right").fontWeight(.bold)
                }
                .foregroundStyle(Sprinkles.ink)
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Sprinkles.card))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Sprinkles.cardShadow, lineWidth: 1.5))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(showMore ? "Open" : "Closed")

            if showMore {
                sizesSection
                levelsSection
                flavorsSection
            }
        }
    }

    private var sizesSection: some View {
        OptionSection(title: "Sizes",
                      helper: orderedIndices.count > 1
                        ? "Each size gets its own ingredients and hands-on time, and its own price. Packaging and decorating levels are shared."
                        : "Most products need just one. Sell it in 6″ and 8″? Add a size for each. Several of the same thing? Use the quantity when you take the order.") {
            // Keyed by id, never by array position: removing a size shifts positions while the
            // list is still drawing the old one (CRUMBLEBAKE-IOS-2).
            ForEach(orderedSizeIDs, id: \.self) { id in
                sizeCard(id, isPrimary: id == orderedSizeIDs.first)
            }
            Button("+ Add another size", action: addSize)
                .font(.crumbBodyBold).foregroundStyle(Sprinkles.link)
        }
    }

    private func sizeCard(_ id: UUID, isPrimary: Bool) -> some View {
        let binding = sizeBinding(id)
        let size = binding.wrappedValue
        let price = bakeries.first.map { PricingEngine.price(template.pricingInput(size: size, designLevel: template.orderedDesignLevels.first, bakery: $0)).price }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField(isPrimary ? "Size name (e.g. 8″ round)" : "Size name (e.g. 6″ round)", text: binding.name)
                    .font(.nunito(17, .black))
                if let price { Text(Money.format(price)).font(.nunito(18, .black)).foregroundStyle(Sprinkles.onMint) }
                if !isPrimary {
                    Button(role: .destructive) { removeSize(size.id) } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(Sprinkles.danger).font(.title3)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(size.name.isEmpty ? "size" : size.name)")
                }
            }
            if isPrimary {
                Text("Uses the costs and time above").font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    if let recipe = template.recipe {
                        VStack(alignment: .leading, spacing: 6) {
                            BatchesStepper(title: "Batches", helper: "\(Money.format(recipe.batchCost * size.batchMultiplier, cents: true)) of \(recipe.name)", value: binding.batchMultiplier)
                        }
                    } else {
                        MoneyQuestionField(label: "Ingredients", value: Binding(
                            get: { template.manualIngredientCost * binding.wrappedValue.batchMultiplier },
                            set: { newCost in
                                let base = template.manualIngredientCost
                                binding.wrappedValue.batchMultiplier = base > 0 ? newCost / base : 1
                            }
                        ))
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(text: "Hands-on time")
                    HoursSlider(hours: binding.laborHours, compact: true)
                }
            }
            if template.showsServings {
                Stepper(value: binding.servings, in: 1...300) {
                    HStack { Text("Serves"); Spacer(); Text("\(size.servings)").font(.crumbBodyBold) }
                }
            }
            if usesUnitLimits {
                NumberBox(value: Binding(get: { binding.wrappedValue.capacityUnits }, set: { binding.wrappedValue.capacityUnits = $0 ?? 1 }),
                          title: "Counts toward your daily limit as")
            }
        }
        .crumbCard()
    }

    private var levelsSection: some View {
        OptionSection(title: "Decorating levels",
                      helper: "You pick one on each order. Each adds decorating time, charged at your hourly rate. Keep one at +0 h for plain orders.") {
            if template.designLevels.isEmpty {
                Text("None. Orders won’t ask about decorating.").font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(levelIDs, id: \.self) { id in
                        let level = levelBinding(id)
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                TextField("Level name", text: level.name).font(.nunito(16, .black))
                                TextField("Example (optional)", text: level.example).font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                            }
                            NumberBox(value: Binding(get: { level.wrappedValue.extraHours }, set: { level.wrappedValue.extraHours = $0 ?? 0; levelsTouched = true }),
                                      prefix: "+", suffix: "h", minWidth: 76)
                            Button(role: .destructive) { removeLevel(id) } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(Sprinkles.danger)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(level.wrappedValue.name)")
                        }
                        .padding(.vertical, 10)
                        if id != levelIDs.last { CrumbDivider() }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous).fill(Sprinkles.card))
            }
            Button("+ Add a level") {
                levelsTouched = true
                template.designLevels.append(DesignLevelOption(name: "", example: "", extraHours: 1))
            }
            .font(.crumbBodyBold).foregroundStyle(Sprinkles.link)
        }
    }

    private var flavorsSection: some View {
        OptionSection(title: "Flavors", helper: "Quick picks when you take an order.") {
            FlowLayout(spacing: 8) {
                ForEach(template.flavorOptions, id: \.self) { f in
                    Button {
                        template.flavorOptions.removeAll { $0 == f }
                    } label: {
                        HStack(spacing: 6) { Text(f); Image(systemName: "xmark").font(.caption.weight(.bold)) }
                            .font(.crumbBodyBold)
                            .foregroundStyle(Sprinkles.ink)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 40)
                            .background(Capsule().fill(Sprinkles.card))
                            .overlay(Capsule().strokeBorder(Sprinkles.cardShadow, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(f)")
                }
            }
            HStack {
                CrumbTextField(placeholder: "Add a flavor", text: $newFlavor)
                    .onSubmit(addFlavor)
                Button("Add", action: addFlavor)
                    .font(.crumbBodyBold).foregroundStyle(Sprinkles.link)
                    .disabled(newFlavor.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    // MARK: Data helpers

    private var trimmedName: String { template.name.trimmingCharacters(in: .whitespaces) }

    private var orderedIndices: [Int] {
        let ids = sizeOrder + template.sizeOptions.map(\.id).filter { !sizeOrder.contains($0) }
        return ids.compactMap { id in template.sizeOptions.firstIndex { $0.id == id } }
    }
    private var primaryIndex: Int? { orderedIndices.first }
    private var primarySize: SizeOption? { primaryIndex.map { template.sizeOptions[$0] } }

    private var orderedSizeIDs: [UUID] { orderedIndices.map { template.sizeOptions[$0].id } }

    /// Levels cheapest first, by id. Order is fixed while the screen is open so a row doesn't
    /// jump away while its hours are being typed.
    @State private var levelOrder: [UUID] = []
    private var levelIDs: [UUID] {
        let known = levelOrder.filter { id in template.designLevels.contains { $0.id == id } }
        let added = template.designLevels.map(\.id).filter { !known.contains($0) }
        return known + added
    }

    /// A binding to one size or level by id, safe if it's removed while the list redraws.
    private func sizeBinding(_ id: UUID) -> Binding<SizeOption> {
        Binding(
            get: { template.sizeOptions.first { $0.id == id } ?? SizeOption(id: id, name: "", servings: 1, batchMultiplier: 1, laborHours: 1) },
            set: { new in if let i = template.sizeOptions.firstIndex(where: { $0.id == id }) { template.sizeOptions[i] = new } }
        )
    }
    private func levelBinding(_ id: UUID) -> Binding<DesignLevelOption> {
        Binding(
            get: { template.designLevels.first { $0.id == id } ?? DesignLevelOption(id: id, name: "", example: "", extraHours: 0) },
            set: { new in if let i = template.designLevels.firstIndex(where: { $0.id == id }) { template.designLevels[i] = new } }
        )
    }

    private var usesUnitLimits: Bool { capacityRules.contains { $0.limitUnits != nil } }

    private func prepare() {
        if template.sizeOptions.isEmpty {
            template.sizeOptions = [SizeOption(name: "Standard", servings: 12, batchMultiplier: 1, laborHours: template.baseLaborHours)]
        }
        if sizeOrder.isEmpty { sizeOrder = template.orderedSizes.map(\.id) }
        if levelOrder.isEmpty { levelOrder = template.orderedDesignLevels.map(\.id) }
        // Typed costs are entered for the main size, so make it the 1× size.
        if template.recipe == nil, let i = primaryIndex {
            let m = template.sizeOptions[i].batchMultiplier
            if m > 0, m != 1 {
                template.manualIngredientCost *= m
                for j in template.sizeOptions.indices { template.sizeOptions[j].batchMultiplier /= m }
            }
        }
        if isNew {
            nameFocused = true
            setCategory(template.category, force: true)
        } else {
            showMore = template.sizeOptions.count > 1
        }
    }

    /// New products get decorating levels that suit the kind: cakes, cupcakes and cookies get
    /// Simple / Detailed / Elaborate; bread and the rest get none, so orders don't ask.
    private func setCategory(_ id: String, force: Bool = false) {
        guard force || template.category != id else { return }
        template.category = id
        guard isNew, !levelsTouched else { return }
        switch id {
        case "cake", "cupcakes": template.designLevels = DesignLevelOption.defaults
        case "cookies": template.designLevels = [
            .init(name: "Simple", example: "One color, sprinkles", extraHours: 0),
            .init(name: "Detailed", example: "Two to three colors, lettering", extraHours: 1),
            .init(name: "Elaborate", example: "Hand-painted, many colors", extraHours: 2),
        ]
        default: template.designLevels = []
        }
    }

    private func useRecipe(_ r: Recipe) {
        template.recipe = r
    }

    private func addSize() {
        let base = primarySize
        let new = SizeOption(name: "", servings: base?.servings ?? 12, batchMultiplier: 1, laborHours: base?.laborHours ?? 1)
        template.sizeOptions.append(new)
        sizeOrder.append(new.id)
    }

    private func removeSize(_ id: UUID) {
        template.sizeOptions.removeAll { $0.id == id }
        sizeOrder.removeAll { $0 == id }
    }

    private func removeLevel(_ id: UUID) {
        levelsTouched = true
        template.designLevels.removeAll { $0.id == id }
    }

    private func addFlavor() {
        let f = newFlavor.trimmingCharacters(in: .whitespaces)
        guard !f.isEmpty, !template.flavorOptions.contains(f) else { newFlavor = ""; return }
        template.flavorOptions.append(f)
        newFlavor = ""
    }

    private func finish() {
        if trimmedName.isEmpty { template.name = "New product" }
        for i in template.sizeOptions.indices where template.sizeOptions[i].name.trimmingCharacters(in: .whitespaces).isEmpty {
            template.sizeOptions[i].name = i == primaryIndex ? "Standard" : "Size \(i + 1)"
        }
        for i in template.designLevels.indices where template.designLevels[i].name.trimmingCharacters(in: .whitespaces).isEmpty {
            template.designLevels[i].name = "Level \(i + 1)"
        }
        if let s = primarySize { template.baseLaborHours = s.laborHours }
        template.updatedAt = .now
        template.needsSync = true
        try? context.save()
        dismiss()
        onFinish(true)
    }
}

// MARK: - Pieces

private struct QuestionHeader: View {
    let number: Int
    let title: String
    var helper: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text("\(number)")
                    .font(.nunito(13, .black))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Sprinkles.accent))
                    .accessibilityHidden(true)
                Text(title).font(.nunito(18, .black)).accessibilityAddTraits(.isHeader)
            }
            if let helper {
                Text(helper).font(.crumbLabel).foregroundStyle(Sprinkles.muted).padding(.leading, 34)
            }
        }
    }
}

private struct OptionSection<Content: View>: View {
    let title: String
    let helper: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.nunito(17, .black)).accessibilityAddTraits(.isHeader)
                Text(helper).font(.crumbLabel).foregroundStyle(Sprinkles.muted).fixedSize(horizontal: false, vertical: true)
            }
            content
        }
    }
}

/// "$ [ 14 ]" with a label above and an optional hint below.
private struct MoneyQuestionField: View {
    let label: String
    var hint: String? = nil
    @Binding var value: Decimal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: label)
            NumberBox(value: Binding(get: { value }, set: { value = $0 ?? 0 }), prefix: "$", minWidth: 110)
            if let hint { Text(hint).font(.crumbCaption).foregroundStyle(Sprinkles.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Hands-on time slider, 15 minutes to 8 hours in quarter hours.
private struct HoursSlider: View {
    @Binding var hours: Decimal
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !compact { Text("Hands-on time").font(.crumbBodyBold) }
                Spacer()
                Text(label).font(.nunito(compact ? 17 : 22, .black))
            }
            Slider(value: Binding(
                get: { NSDecimalNumber(decimal: hours).doubleValue },
                set: { hours = Decimal((($0 * 4).rounded()) / 4) }
            ), in: 0.25...8, step: 0.25)
            .tint(Sprinkles.accent)
            .accessibilityLabel("Hands-on time")
            .accessibilityValue(label)
            if !compact {
                HStack { Text("15 min"); Spacer(); Text("8 h") }.font(.crumbCaption).foregroundStyle(Sprinkles.muted)
            }
        }
        .modifier(CompactCard(enabled: !compact))
    }

    private var label: String {
        let h = NSDecimalNumber(decimal: hours).doubleValue
        if h < 1 { return "\(Int((h * 60).rounded())) min" }
        return "\(hours.formatted()) h"
    }
}

private struct CompactCard: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.crumbCard() } else { content }
    }
}

/// − 2 + stepper for recipe batches, in halves.
private struct BatchesStepper: View {
    let title: String
    var helper: String? = nil
    @Binding var value: Decimal

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.crumbBodyBold)
                if let helper { Text(helper).font(.crumbLabel).foregroundStyle(Sprinkles.muted) }
            }
            Spacer()
            Stepper(value: Binding(
                get: { NSDecimalNumber(decimal: value).doubleValue },
                set: { value = Decimal($0) }
            ), in: 0.5...20, step: 0.5) {
                Text(value.formatted()).font(.nunito(18, .black))
            }
            .fixedSize()
        }
    }
}
