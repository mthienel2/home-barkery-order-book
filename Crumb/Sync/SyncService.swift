import Foundation
import Observation
import SwiftData
import Supabase

/// Offline-first sync between SwiftData and Supabase (spec: "Offline").
///
/// - The app works fully without a network. Every local change sets `needsSync`.
/// - On launch, when the app returns to the foreground and after edits, `syncNow()`:
///     1. makes sure there is a Supabase session (anonymous; Sign in with Apple links it later),
///     2. makes sure the bakery row exists (or adopts the server's after a reinstall),
///     3. pushes dirty rows (upsert) and pending deletions, uploads new photos,
///     4. pulls rows changed on the server since the last pull; last write wins by `updated_at`.
@MainActor
@Observable
final class SyncService {
    enum Status: Equatable { case notConfigured, idle, syncing, synced(Date), offline(String) }

    private(set) var status: Status = .notConfigured
    private var client: SupabaseClient?
    private var container: ModelContainer?
    private var isRunning = false

    @ObservationIgnored private var saveObserver: NSObjectProtocol?
    @ObservationIgnored private var pendingSync: Task<Void, Never>?

    private var lastPull: Date? {
        get { UserDefaults.standard.object(forKey: "sync.lastPull") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "sync.lastPull") }
    }

    var isConfigured: Bool { client != nil }

    var statusText: String {
        switch status {
        case .notConfigured: "Backup not set up"
        case .idle: "Not synced yet"
        case .syncing: "Syncing…"
        case .synced(let d): "Synced " + d.formatted(.relative(presentation: .named))
        case .offline: "Offline · saved on this device"
        }
    }

    init() {
        guard
            let urlString = Bundle.main.object(forInfoDictionaryKey: "SupabaseURL") as? String,
            let url = URL(string: urlString), url.host != nil,
            let key = Bundle.main.object(forInfoDictionaryKey: "SupabasePublishableKey") as? String, !key.isEmpty
        else { return }
        client = SupabaseClient(supabaseURL: url, supabaseKey: key)
        status = .idle
    }

    func start(container: ModelContainer) async {
        self.container = container
        // Push local edits a couple of seconds after they're saved (debounced).
        saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleSync() }
        }
        await refreshAccount()
        await syncNow()
    }

    func scheduleSync(after seconds: Double = 2) {
        guard client != nil, !isRunning else { return }
        pendingSync?.cancel()
        pendingSync = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    func syncNow() async {
        guard let client, let container, !isRunning else { return }
        isRunning = true
        status = .syncing
        defer { isRunning = false }
        let context = container.mainContext
        do {
            let userID = try await ensureSession(client)
            let bakery = try await ensureBakery(client, userID: userID, context: context)
            try await push(client, bakery: bakery, context: context)
            try await pull(client, bakery: bakery, context: context)
            try context.save()
            status = .synced(.now)
        } catch {
            status = .offline(error.localizedDescription)
            if !(error is URLError) { Telemetry.record(error, context: "sync") }
        }
    }

    // MARK: Session & bakery

    private func ensureSession(_ client: SupabaseClient) async throws -> UUID {
        if let session = try? await client.auth.session { return session.user.id }
        // Requires "Allow anonymous sign-ins" in Supabase → Authentication → Sign In / Providers.
        let session = try await client.auth.signInAnonymously()
        // First launch: refreshAccount() ran before this session existed, so identify now.
        // Otherwise PostHog and RevenueCat keep the device's anonymous ids until the next launch.
        Telemetry.identify(userID: session.user.id, signedInWithApple: false)
        return session.user.id
    }

    private func ensureBakery(_ client: SupabaseClient, userID: UUID, context: ModelContext) async throws -> Bakery {
        guard let local = try context.fetch(FetchDescriptor<Bakery>()).first else {
            throw SyncError.noLocalBakery
        }
        let remote: [BakeryRecord] = try await client.from("bakeries").select().eq("owner_user_id", value: userID.uuidString).execute().value
        if let server = remote.first, server.id != local.id {
            // Reinstall with a surviving Keychain session: the server copy wins over fresh local defaults.
            try adoptServerBakery(server, replacing: local, context: context)
            lastPull = nil
            return local
        }
        if remote.isEmpty { local.needsSync = true }
        return local
    }

    private func adoptServerBakery(_ server: BakeryRecord, replacing local: Bakery, context: ModelContext) throws {
        let localOrders = try context.fetchCount(FetchDescriptor<Order>())
        if localOrders == 0 {
            try context.delete(model: ProductTemplate.self)
            try context.delete(model: CapacityRule.self)
        }
        local.id = server.id
        server.apply(to: local)
        local.needsSync = false
    }

    // MARK: Push

    private func push(_ client: SupabaseClient, bakery: Bakery, context: ModelContext) async throws {
        let b = bakery.id
        if bakery.needsSync {
            try await client.from("bakeries").upsert(BakeryRecord(bakery)).execute()
            bakery.needsSync = false
        }

        let customers = try context.fetch(FetchDescriptor<Customer>(predicate: #Predicate { $0.needsSync == true }))
        if !customers.isEmpty {
            try await client.from("customers").upsert(customers.map { CustomerRecord($0, bakery: b) }).execute()
            customers.forEach { $0.needsSync = false }
        }

        let ingredients = try context.fetch(FetchDescriptor<Ingredient>(predicate: #Predicate { $0.needsSync == true }))
        if !ingredients.isEmpty {
            try await client.from("ingredients").upsert(ingredients.map { IngredientRecord($0, bakery: b) }).execute()
            ingredients.forEach { $0.needsSync = false }
        }

        let recipes = try context.fetch(FetchDescriptor<Recipe>(predicate: #Predicate { $0.needsSync == true }))
        for recipe in recipes {
            try await client.from("recipes").upsert(RecipeRecord(recipe, bakery: b)).execute()
            let items = recipe.items.compactMap { item -> RecipeItemRecord? in
                guard let ing = item.ingredient else { return nil }
                return RecipeItemRecord(id: item.id, bakery_id: b, recipe_id: recipe.id, ingredient_id: ing.id, qty: item.qty, unit: item.unit)
            }
            // Ingredients referenced by the recipe must exist first.
            let unsynced = recipe.items.compactMap(\.ingredient).filter(\.needsSync)
            if !unsynced.isEmpty {
                try await client.from("ingredients").upsert(unsynced.map { IngredientRecord($0, bakery: b) }).execute()
                unsynced.forEach { $0.needsSync = false }
            }
            if !items.isEmpty { try await client.from("recipe_items").upsert(items).execute() }
            recipe.needsSync = false
        }

        let products = try context.fetch(FetchDescriptor<ProductTemplate>(predicate: #Predicate { $0.needsSync == true }))
        if !products.isEmpty {
            try await client.from("products").upsert(products.map { ProductRecord($0, bakery: b) }).execute()
            products.forEach { $0.needsSync = false }
        }

        let rules = try context.fetch(FetchDescriptor<CapacityRule>(predicate: #Predicate { $0.needsSync == true }))
        if !rules.isEmpty {
            try await client.from("capacity_rules").upsert(rules.map { CapacityRuleRecord($0, bakery: b) }).execute()
            rules.forEach { $0.needsSync = false }
        }

        let blackouts = try context.fetch(FetchDescriptor<BlackoutDate>(predicate: #Predicate { $0.needsSync == true }))
        if !blackouts.isEmpty {
            try await client.from("blackout_dates").upsert(blackouts.map { BlackoutRecord($0, bakery: b) }, onConflict: "id").execute()
            blackouts.forEach { $0.needsSync = false }
        }

        let orders = try context.fetch(FetchDescriptor<Order>(predicate: #Predicate { $0.needsSync == true }))
        for order in orders {
            // Customers referenced by the order must exist first.
            if let c = order.customer, c.needsSync {
                try await client.from("customers").upsert(CustomerRecord(c, bakery: b)).execute()
                c.needsSync = false
            }
            try await client.from("orders").upsert(OrderRecord(order, bakery: b)).execute()
            if !order.items.isEmpty {
                try await client.from("order_items").upsert(order.items.map { OrderItemRecord($0, order: order.id, bakery: b) }).execute()
            }
            if !order.payments.isEmpty {
                try await client.from("payments").upsert(order.payments.map { PaymentRecord($0, order: order.id, bakery: b) }).execute()
            }
            for photo in order.photos where photo.storagePath == nil {
                guard let data = photo.imageData else { continue }
                let path = "\(b.uuidString.lowercased())/\(order.id.uuidString.lowercased())/\(photo.id.uuidString.lowercased()).jpg"
                try await client.storage.from("order-photos").upload(path, data: data, options: FileOptions(contentType: "image/jpeg", upsert: true))
                try await client.from("order_photos").upsert(OrderPhotoRecord(id: photo.id, bakery_id: b, order_id: order.id, storage_path: path, kind: photo.kindRaw)).execute()
                photo.storagePath = path
            }
            order.needsSync = false
        }

        let deletions = try context.fetch(FetchDescriptor<PendingDeletion>())
        for d in deletions {
            try await client.from(d.table).delete().eq("id", value: d.rowID.uuidString).execute()
            context.delete(d)
        }
        try context.save()
    }

    // MARK: Pull

    private func pull(_ client: SupabaseClient, bakery: Bakery, context: ModelContext) async throws {
        let since = lastPull.map { $0.addingTimeInterval(-60) } ?? Date(timeIntervalSince1970: 0) // small overlap for clock skew
        let sinceISO = since.ISO8601Format()
        let started = Date.now
        let b = bakery.id.uuidString

        let customers: [CustomerRecord] = try await client.from("customers").select().eq("bakery_id", value: b).gt("updated_at", value: sinceISO).execute().value
        for row in customers {
            let id = row.id
            let local = try context.fetch(FetchDescriptor<Customer>(predicate: #Predicate { $0.id == id })).first
            if let local {
                if row.updated_at > local.updatedAt && !local.needsSync { row.apply(to: local) }
            } else {
                let c = Customer(id: row.id, name: row.name)
                row.apply(to: c)
                context.insert(c)
            }
        }

        let ingredients: [IngredientRecord] = try await client.from("ingredients").select().eq("bakery_id", value: b).gt("updated_at", value: sinceISO).execute().value
        for row in ingredients {
            let id = row.id
            if let local = try context.fetch(FetchDescriptor<Ingredient>(predicate: #Predicate { $0.id == id })).first {
                if row.updated_at > local.updatedAt && !local.needsSync { row.apply(to: local) }
            } else {
                let i = Ingredient(id: row.id, name: row.name, purchaseUnit: row.purchase_unit, purchaseQty: row.purchase_qty, purchaseCost: row.purchase_cost)
                row.apply(to: i)
                context.insert(i)
            }
        }

        let recipes: [RecipeRecord] = try await client.from("recipes").select().eq("bakery_id", value: b).gt("updated_at", value: sinceISO).execute().value
        for row in recipes {
            let id = row.id
            let recipe: Recipe
            if let local = try context.fetch(FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == id })).first {
                guard row.updated_at > local.updatedAt && !local.needsSync else { continue }
                recipe = local
            } else {
                recipe = Recipe(id: row.id, name: row.name)
                context.insert(recipe)
            }
            row.apply(to: recipe)
            // Replace the item list with the server's.
            let items: [RecipeItemRecord] = try await client.from("recipe_items").select().eq("recipe_id", value: id.uuidString).execute().value
            let serverIDs = Set(items.map(\.id))
            for local in recipe.items where !serverIDs.contains(local.id) {
                recipe.items.removeAll { $0.id == local.id }
                context.delete(local)
            }
            for i in items {
                let ingID = i.ingredient_id
                guard let ing = try context.fetch(FetchDescriptor<Ingredient>(predicate: #Predicate { $0.id == ingID })).first else { continue }
                if let existing = recipe.items.first(where: { $0.id == i.id }) {
                    existing.ingredient = ing; existing.qty = i.qty; existing.unit = i.unit
                } else {
                    recipe.items.append(RecipeItem(id: i.id, ingredient: ing, qty: i.qty, unit: i.unit))
                }
            }
            recipe.needsSync = false
        }

        let products: [ProductRecord] = try await client.from("products").select().eq("bakery_id", value: b).gt("updated_at", value: sinceISO).execute().value
        for row in products {
            let id = row.id
            let product: ProductTemplate
            if let local = try context.fetch(FetchDescriptor<ProductTemplate>(predicate: #Predicate { $0.id == id })).first {
                guard row.updated_at > local.updatedAt && !local.needsSync else { continue }
                product = local
            } else {
                product = ProductTemplate(id: row.id, name: row.name)
                context.insert(product)
            }
            row.apply(to: product)
            if let rid = row.recipe_id {
                product.recipe = try context.fetch(FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == rid })).first
            } else {
                product.recipe = nil
            }
        }

        let rules: [CapacityRuleRecord] = try await client.from("capacity_rules").select().eq("bakery_id", value: b).gt("updated_at", value: sinceISO).execute().value
        for row in rules {
            let id = row.id
            let local = try context.fetch(FetchDescriptor<CapacityRule>(predicate: #Predicate { $0.id == id })).first
            if let local {
                if row.updated_at > local.updatedAt && !local.needsSync { row.apply(to: local) }
            } else {
                let r = CapacityRule(id: row.id, scope: CapacityScope(rawValue: row.scope) ?? .day)
                row.apply(to: r)
                context.insert(r)
            }
        }

        let blackouts: [BlackoutRecord] = try await client.from("blackout_dates").select().eq("bakery_id", value: b).gt("updated_at", value: sinceISO).execute().value
        for row in blackouts {
            let id = row.id
            if try context.fetch(FetchDescriptor<BlackoutDate>(predicate: #Predicate { $0.id == id })).first == nil,
               let date = BlackoutRecord.dayFormatter.date(from: row.date) {
                let d = BlackoutDate(id: row.id, date: date, reason: row.reason)
                d.needsSync = false
                context.insert(d)
            }
        }

        let orders: [OrderRecord] = try await client.from("orders").select().eq("bakery_id", value: b).gt("updated_at", value: sinceISO).execute().value
        for row in orders {
            let id = row.id
            let order: Order
            if let local = try context.fetch(FetchDescriptor<Order>(predicate: #Predicate { $0.id == id })).first {
                guard row.updated_at > local.updatedAt && !local.needsSync else { continue }
                order = local
            } else {
                order = Order(id: row.id, pickupAt: row.pickup_at)
                context.insert(order)
            }
            row.apply(to: order)
            if let cid = row.customer_id {
                order.customer = try context.fetch(FetchDescriptor<Customer>(predicate: #Predicate { $0.id == cid })).first
            }
            let oid = order.id.uuidString
            let payments: [PaymentRecord] = try await client.from("payments").select().eq("order_id", value: oid).execute().value
            let known = Set(order.payments.map(\.id))
            for p in payments where !known.contains(p.id) {
                let entry = PaymentEntry(id: p.id, kind: PaymentKind(rawValue: p.kind) ?? .deposit, amount: p.amount,
                                         method: PaymentMethod(rawValue: p.method) ?? .other, at: p.created_at)
                entry.needsSync = false
                order.payments.append(entry)
            }
            let items: [OrderItemRecord] = try await client.from("order_items").select().eq("order_id", value: oid).execute().value
            for i in items where !order.items.contains(where: { $0.id == i.id }) {
                let pid = i.product_id
                let product = try pid.flatMap { p in try context.fetch(FetchDescriptor<ProductTemplate>(predicate: #Predicate { $0.id == p })).first }
                order.items.append(OrderItem(id: i.id, product: product, options: i.options, qty: i.qty, unitPrice: i.unit_price))
            }
            // Photos added on another device: download any we don't have yet.
            let photoRows: [OrderPhotoRecord] = try await client.from("order_photos").select().eq("order_id", value: oid).execute().value
            let localPhotoIDs = Set(order.photos.map(\.id))
            for p in photoRows where !localPhotoIDs.contains(p.id) {
                guard let data = try? await client.storage.from("order-photos").download(path: p.storage_path) else { continue }
                let photo = OrderPhoto(id: p.id, kind: PhotoKind(rawValue: p.kind) ?? .inspiration, imageData: data)
                photo.storagePath = p.storage_path
                order.photos.append(photo)
            }
            order.needsSync = false
        }

        lastPull = started
    }

    // MARK: Account (Sign in with Apple, deletion)

    /// Email of the linked Apple account; nil while the bakery is on an anonymous session.
    private(set) var accountEmail: String?
    private(set) var isSignedInWithApple = false

    func refreshAccount() async {
        guard let client, let user = try? await client.auth.session.user else { return }
        isSignedInWithApple = !user.isAnonymous
        accountEmail = user.email
        Telemetry.identify(userID: user.id, signedInWithApple: isSignedInWithApple)
    }

    enum LinkResult { case linked, existingAccount }

    /// Signs in with Apple and moves this device's bakery onto that account.
    /// If the Apple account already has a bakery (another device), returns `.existingAccount` and keeps
    /// the anonymous session's tokens so the baker can choose: `useExistingAccount()` or `cancelLink()`.
    func signInWithApple(idToken: String, nonce: String) async throws -> LinkResult {
        guard let client else { throw SyncError.notConfigured }
        let anon = try await client.auth.refreshSession()
        anonymousSession = anon
        _ = try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce))
        let response: ClaimResponse = try await client.functions.invoke(
            "claim-bakery",
            options: FunctionInvokeOptions(body: ["anon_access_token": anon.accessToken])
        )
        if let error = response.error { throw SyncError.server(error) }
        await refreshAccount()
        Telemetry.track(.signedInWithApple, ["had_existing_bakery": response.result == "existing"])
        if response.result == "existing" { return .existingAccount }
        anonymousSession = nil
        await syncNow()
        return .linked
    }

    /// Replace this device's data with the Apple account's bakery.
    func useExistingAccount() async {
        anonymousSession = nil
        guard let container else { return }
        wipeLocalData(in: container.mainContext)
        await syncNow()
    }

    /// Go back to the anonymous session and keep this device's data.
    func cancelLink() async {
        guard let client, let anon = anonymousSession else { return }
        _ = try? await client.auth.setSession(accessToken: anon.accessToken, refreshToken: anon.refreshToken)
        anonymousSession = nil
        await refreshAccount()
    }

    @ObservationIgnored private var anonymousSession: Session?

    // MARK: Feedback

    struct FeedbackRecord: Encodable {
        var message: String
        var reply_to: String?
        var app_version: String
        var device: String
        var os_version: String
    }

    /// Saves feedback to Supabase (insert-only table; read it in the dashboard).
    func sendFeedback(_ message: String, replyTo: String?) async throws {
        guard let client else { throw SyncError.notConfigured }
        _ = try await ensureSession(client)
        let row = FeedbackRecord(message: message, reply_to: replyTo, app_version: AppInfo.version,
                                 device: AppInfo.deviceModel, os_version: AppInfo.osVersion)
        try await client.from("feedback").insert(row, returning: .minimal).execute()
        // Supabase keeps the record; Sentry's User Feedback emails it to you.
        Telemetry.sendFeedback(message, replyTo: replyTo)
        Telemetry.track(.feedbackSent, ["wants_reply": replyTo != nil])
    }

    /// Deletes the bakery, its photos and the account on the server, then clears this device.
    func deleteAccount() async throws {
        guard let client, let container else { throw SyncError.notConfigured }
        let response: ClaimResponse = try await client.functions.invoke("delete-account")
        if let error = response.error { throw SyncError.server(error) }
        try? await client.auth.signOut()
        Telemetry.reset()
        wipeLocalData(in: container.mainContext)
        isSignedInWithApple = false
        accountEmail = nil
    }

    /// Clears every local row and starts again from a fresh bakery (first-run defaults).
    func wipeLocalData(in context: ModelContext) {
        // Children first, then parents.
        try? context.delete(model: PaymentEntry.self)
        try? context.delete(model: OrderPhoto.self)
        try? context.delete(model: OrderItem.self)
        try? context.delete(model: Order.self)
        try? context.delete(model: Customer.self)
        try? context.delete(model: RecipeItem.self)
        try? context.delete(model: ProductTemplate.self)
        try? context.delete(model: Recipe.self)
        try? context.delete(model: Ingredient.self)
        try? context.delete(model: CapacityRule.self)
        try? context.delete(model: BlackoutDate.self)
        try? context.delete(model: PendingDeletion.self)
        try? context.delete(model: Bakery.self)
        try? context.save()
        Seed.ensureDefaults(in: context)
        lastPull = nil
    }

    struct ClaimResponse: Decodable {
        var result: String?
        var error: String?
    }

    enum SyncError: LocalizedError {
        case noLocalBakery, notConfigured, server(String)
        var errorDescription: String? {
            switch self {
            case .noLocalBakery: "No local bakery yet."
            case .notConfigured: "Cloud backup isn’t set up in this build."
            case .server(let message): message
            }
        }
    }
}
