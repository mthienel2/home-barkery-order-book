import SwiftUI
import SwiftData

// Costing library (spec: "Ingredient library with cost per purchase unit; recipes that roll up cost per batch").

// MARK: - Ingredients

struct IngredientsList: View {
    @Query(sort: \Ingredient.name) private var ingredients: [Ingredient]
    @Environment(\.isReadOnly) private var isReadOnly
    @State private var editing: Ingredient?
    @State private var showNew = false

    var body: some View {
        VStack(spacing: 10) {
            if ingredients.isEmpty {
                Text("Add what you buy (flour, butter, eggs…) with the price you paid. Recipes use these to work out your cost per batch.")
                    .font(.crumbLabel)
                    .foregroundStyle(Sprinkles.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .crumbCard()
            }
            ForEach(ingredients) { ing in
                Button { editing = ing } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ing.name).font(.crumbBodyBold)
                            Text("\(Money.format(ing.purchaseCost, cents: true)) for \(ing.purchaseQty.formatted()) \(ing.purchaseUnit)")
                                .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                        }
                        Spacer()
                        Text("\(Money.format(ing.costPerUnit, cents: true))/\(ing.purchaseUnit)")
                            .font(.crumbLabelBold)
                    }
                    .foregroundStyle(Sprinkles.ink)
                    .crumbCard(vertical: 14, horizontal: 16)
                }
                .buttonStyle(.plain)
                .disabled(isReadOnly)
            }
            Button("+ Add ingredient") { showNew = true }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(isReadOnly)
        }
        .sheet(item: $editing) { IngredientEditor(ingredient: $0) }
        .sheet(isPresented: $showNew) { IngredientEditor(ingredient: nil) }
    }
}

struct IngredientEditor: View {
    let ingredient: Ingredient?
    /// Called with the saved ingredient (a recipe adding a brand-new one uses it right away).
    var onSaved: (Ingredient) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var unit = "lb"
    @State private var qty: Decimal = 1
    @State private var cost: Decimal = 0
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (e.g. Butter)", text: $name)
                    DecimalField(title: "Price paid", prefix: "$", value: $cost)
                    DecimalField(title: "Amount", value: $qty)
                    Picker("Unit", selection: $unit) {
                        ForEach(Units.all, id: \.self) { Text($0).tag($0) }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if name.trimmingCharacters(in: .whitespaces).isEmpty {
                            MissingHint("Add a name to save this ingredient.")
                        } else if qty <= 0 {
                            MissingHint("Enter an amount above 0 to save.")
                        }
                        Text("Enter it the way you buy it, e.g. $4.50 for 5 lb of flour, or $4 for 12 each of eggs.")
                    }
                }
                if let ingredient, (ingredient.usedIn.isEmpty) {
                    Section { Button("Delete ingredient", role: .destructive) { confirmDelete = true } }
                } else if let ingredient {
                    Section { Text("Used in \(ingredient.usedIn.joined(separator: ", "))").foregroundStyle(Sprinkles.muted) }
                }
            }
            .font(.crumbBody)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Sprinkles.background)
            .navigationTitle(ingredient == nil ? "New ingredient" : "Edit ingredient")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || qty <= 0)
                }
            }
            .alert("Delete \(name)?", isPresented: $confirmDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    guard let ing = ingredient else { dismiss(); return }
                    SafeDelete.afterClosing(dismiss) {
                        context.insert(PendingDeletion(table: "ingredients", rowID: ing.id))
                        context.delete(ing)
                        try? context.save()
                    }
                }
            }
        }
        .onAppear {
            guard let ingredient else { return }
            name = ingredient.name; unit = ingredient.purchaseUnit; qty = ingredient.purchaseQty; cost = ingredient.purchaseCost
        }
    }

    private func save() {
        let target: Ingredient
        if let ingredient {
            target = ingredient
        } else {
            target = Ingredient(name: name, purchaseUnit: unit, purchaseQty: qty, purchaseCost: cost)
            context.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.purchaseUnit = unit
        target.purchaseQty = qty
        target.purchaseCost = cost
        target.updatedAt = .now
        target.needsSync = true
        try? context.save()
        onSaved(target)
        dismiss()
    }
}

extension Ingredient {
    /// Names of recipes that use this ingredient (fetched lazily; small libraries).
    var usedIn: [String] {
        guard let context = modelContext else { return [] }
        let id = self.id
        let items = (try? context.fetch(FetchDescriptor<RecipeItem>(predicate: #Predicate { $0.ingredient?.id == id }))) ?? []
        return Array(Set(items.compactMap { $0.recipe?.name })).sorted()
    }
}

// MARK: - Recipes

struct RecipesList: View {
    @Query(sort: \Recipe.name) private var recipes: [Recipe]
    @Environment(\.modelContext) private var context
    @Environment(\.isReadOnly) private var isReadOnly
    @State private var newRecipe: Recipe?

    var body: some View {
        VStack(spacing: 10) {
            if recipes.isEmpty {
                Text("Build a recipe from your ingredients to see what one batch costs. Link it to a product and the suggested price follows your real costs.")
                    .font(.crumbLabel)
                    .foregroundStyle(Sprinkles.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .crumbCard()
            }
            ForEach(recipes) { r in
                NavigationLink { RecipeEditor(recipe: r) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(.crumbBodyBold)
                            Text("\(r.items.count) ingredients\(r.yieldNote.isEmpty ? "" : " · \(r.yieldNote)")")
                                .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                        }
                        Spacer()
                        Text(Money.format(r.batchCost, cents: true)).font(.nunito(18, .black))
                    }
                    .foregroundStyle(Sprinkles.ink)
                    .crumbCard(vertical: 14, horizontal: 16)
                }
                .buttonStyle(.plain)
            }
            Button("+ Add recipe") {
                // Opens the editor on a fresh recipe; it's only kept if they tap Add.
                let r = Recipe(name: "", yieldNote: "")
                context.insert(r)
                newRecipe = r
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(isReadOnly)
        }
        .sheet(item: $newRecipe) { r in
            NavigationStack { RecipeEditor(recipe: r, isNew: true) }
                .interactiveDismissDisabled()
        }
    }
}

struct RecipeEditor: View {
    @Bindable var recipe: Recipe
    /// A recipe that doesn't exist yet: shown in a sheet with Cancel (throw away) and Add.
    var isNew = false
    /// Called with the new recipe when Add is tapped (the product editor links it right away).
    var onAdded: (Recipe) -> Void = { _ in }
    @FocusState private var nameFocused: Bool
    @Query(sort: \Ingredient.name) private var ingredients: [Ingredient]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isReadOnly) private var isReadOnly
    @State private var showNewIngredient = false
    @State private var confirmDelete = false

    var body: some View {
        // Deleted while still on screen (closing animation, list refresh): draw nothing.
        if recipe.isAlive { content } else { Color.clear }
    }

    @ViewBuilder private var content: some View {
        Form {
            Section {
                TextField("Recipe name (e.g. Vanilla sponge)", text: $recipe.name)
                    .focused($nameFocused)
                TextField("Makes (e.g. one 8″ layer)", text: $recipe.yieldNote)
            } footer: {
                if isNew && recipe.name.trimmingCharacters(in: .whitespaces).isEmpty {
                    MissingHint("Name your recipe to add it.")
                }
            }
            Section {
                ForEach(recipe.items.sorted { ($0.ingredient?.name ?? "") < ($1.ingredient?.name ?? "") }) { item in
                    RecipeItemRow(item: item, ingredients: ingredients) { remove(item) }
                }
                .onDelete(perform: deleteItems)
                // Always offered: pick a saved ingredient, or create one here and it's added.
                Menu {
                    if !ingredients.isEmpty {
                        Section("Your ingredients") {
                            ForEach(ingredients) { ing in Button(ing.name) { addItem(ing) } }
                        }
                    }
                    Button("New ingredient", systemImage: "plus") { showNewIngredient = true }
                } label: {
                    Label("Add ingredient", systemImage: "plus.circle.fill")
                        .font(.crumbBodyBold)
                        .foregroundStyle(Sprinkles.link)
                }
                if ingredients.isEmpty {
                    Text("No ingredients saved yet. Tap Add ingredient › New ingredient and enter it the way you buy it, like $4.50 for 5 lb of flour.")
                        .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                }
            } header: { Text("Ingredients") } footer: {
                Text("Tap − to remove an ingredient. Units convert automatically within weight (g, oz, lb…) or volume (cup, tbsp…).")
            }
            Section {
                HStack {
                    Text("Cost per batch")
                    Spacer()
                    Text(Money.format(recipe.batchCost, cents: true)).font(.nunito(20, .black))
                }
            }
            if !isNew {
                Section {
                    Button("Delete recipe", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .disabled(isReadOnly)
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle(isNew ? "New recipe" : recipe.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        let r = recipe
                        SafeDelete.afterClosing(dismiss) {
                            context.insert(PendingDeletion(table: "recipes", rowID: r.id))
                            context.delete(r)
                            try? context.save()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { markChanged(); onAdded(recipe); dismiss() }
                        .disabled(recipe.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .sheet(isPresented: $showNewIngredient) { IngredientEditor(ingredient: nil) { addItem($0) } }
        .onAppear { if isNew { nameFocused = true } }
        .onDisappear { if !isNew { markChanged() } }
        .alert("Delete \(recipe.name)?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                let r = recipe
                SafeDelete.afterClosing(dismiss) {
                    context.insert(PendingDeletion(table: "recipes", rowID: r.id))
                    context.delete(r)
                    try? context.save()
                }
            }
        } message: { Text("Products using it go back to a typed-in ingredient cost.") }
    }

    private func addItem(_ ing: Ingredient) {
        let unit = Units.weight[ing.purchaseUnit] != nil ? "g" : (Units.volume[ing.purchaseUnit] != nil ? "cup" : ing.purchaseUnit)
        recipe.items.append(RecipeItem(ingredient: ing, qty: 1, unit: unit))
        markChanged()
    }

    private func remove(_ item: RecipeItem) {
        context.insert(PendingDeletion(table: "recipe_items", rowID: item.id))
        recipe.items.removeAll { $0.id == item.id }
        markChanged()
        // Its row may still be drawing; delete the object once the list has moved on.
        SafeDelete.afterClosing { context.delete(item); try? context.save() }
    }

    private func deleteItems(_ offsets: IndexSet) {
        let sorted = recipe.items.sorted { ($0.ingredient?.name ?? "") < ($1.ingredient?.name ?? "") }
        for i in offsets {
            let item = sorted[i]
            context.insert(PendingDeletion(table: "recipe_items", rowID: item.id))
            recipe.items.removeAll { $0.id == item.id }
            SafeDelete.afterClosing { context.delete(item); try? context.save() }
        }
        markChanged()
    }

    private func markChanged() {
        guard recipe.modelContext != nil, !recipe.isDeleted else { return }
        recipe.updatedAt = .now
        recipe.needsSync = true
        try? context.save()
    }
}

private struct RecipeItemRow: View {
    @Bindable var item: RecipeItem
    let ingredients: [Ingredient]
    var onRemove: () -> Void = {}

    var body: some View {
        // Removed (or deleted by a sync) while the list is still drawing it: draw nothing.
        if item.isAlive && item.recipe != nil { content } else { Color.clear }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.ingredient?.name ?? "Missing ingredient").font(.crumbBodyBold)
                Spacer()
                Text(item.isConvertible ? Money.format(item.cost, cents: true) : "—").font(.crumbBodyBold)
                Button(action: onRemove) {
                    Image(systemName: "minus.circle.fill").foregroundStyle(Sprinkles.danger)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(item.ingredient?.name ?? "ingredient")")
            }
            HStack {
                NumberBox(value: Binding(get: { item.qty }, set: { item.qty = $0 ?? 0 }), placeholder: "Qty", minWidth: 80)
                Picker("Unit", selection: $item.unit) {
                    ForEach(Units.all, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                Spacer()
            }
            if !item.isConvertible, let ing = item.ingredient {
                Text("Can’t convert \(item.unit) to \(ing.purchaseUnit). Use a \(Units.weight[ing.purchaseUnit] != nil ? "weight" : Units.volume[ing.purchaseUnit] != nil ? "volume" : "count") unit.")
                    .font(.crumbCaption)
                    .foregroundStyle(Sprinkles.dueFG)
            }
        }
        .padding(.vertical, 4)
    }
}
