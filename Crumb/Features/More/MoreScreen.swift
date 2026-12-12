import SwiftUI
import SwiftData
import PhotosUI
import UIKit

/// Mockup: project/AppMore.dc.html — bakery profile, Storefront upgrade card, Customers,
/// Products, Business profile, Capacity, Deposits, Backup & export.
struct MoreScreen: View {
    @Query private var bakeries: [Bakery]
    @Query private var customers: [Customer]
    @Query private var templates: [ProductTemplate]
    @Query private var orders: [Order]
    @Environment(SyncService.self) private var sync
    @Environment(SubscriptionStore.self) private var subscriptions
    @State private var showManage = false
    @State private var showPaywall = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: "Settings")
                    VStack(spacing: 14) {
                        profileCard
                        storefrontCard
                        VStack(spacing: 0) {
                            link("Customers", "Everyone you bake for, with allergies and birthdays", count: customers.count) { CustomersView() }
                            CrumbDivider().padding(.horizontal, 16)
                            link("Products & recipes", "What you sell and what it costs to make", count: templates.count) { ProductsListView() }
                            CrumbDivider().padding(.horizontal, 16)
                            link("Business profile", "Your name, logo and how customers pay you") { if let b = bakeries.first { BusinessProfileView(bakery: b) } }
                        }
                        .crumbCard(padding: 0)
                        VStack(spacing: 0) {
                            link("Capacity", "How many orders you can take") { CapacitySettingsView() }
                            CrumbDivider().padding(.horizontal, 16)
                            link("Deposits", depositSubtitle) { if let b = bakeries.first { DepositSettingsView(bakery: b) } }
                            CrumbDivider().padding(.horizontal, 16)
                            link("Backup & export", sync.statusText + " · export CSV") { BackupView() }
                        }
                        .crumbCard(padding: 0)
                        VStack(spacing: 0) {
                            Button {
                                if subscriptions.isActive { showManage = true } else { showPaywall = true }
                            } label: {
                                rowLabel("Subscription", subscriptions.isActive ? "Change plan or cancel" : "Subscribe to keep editing")
                            }
                            .buttonStyle(.plain)
                            CrumbDivider().padding(.horizontal, 16)
                            link("Account", "Back up with Apple, use on another device") { AccountView() }
                            CrumbDivider().padding(.horizontal, 16)
                            link("Help & feedback", "Questions, ideas, something broken") { HelpView() }
                        }
                        .crumbCard(padding: 0)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .crumbScreen()
            .toolbar(.hidden, for: .navigationBar)
            .manageSubscriptionsSheet(isPresented: $showManage)
            .onChange(of: showManage) { _, open in if !open { Task { await subscriptions.refreshStatus() } } }
            .sheet(isPresented: $showPaywall) { PaywallView(canClose: true, onDone: {}) }
        }
    }

    private func rowLabel(_ title: String, _ subtitle: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.crumbBodyBold)
                Text(subtitle).font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Sprinkles.muted)
        }
        .foregroundStyle(Sprinkles.ink)
        .padding(.horizontal, 16)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }

    private var depositSubtitle: String {
        guard let b = bakeries.first else { return "" }
        return "Default \(NSDecimalNumber(decimal: b.depositPctDefault * 100).intValue)%, reminders"
    }

    private var profileCard: some View {
        HStack(spacing: 14) {
            Group {
                if let data = bakeries.first?.logoData, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Text(String((bakeries.first?.name.first ?? "C"))).font(.nunito(22, .black))
                }
            }
            .frame(width: 56, height: 56)
            .background(Circle().fill(Sprinkles.softPink))
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(bakeries.first.map { $0.name.isEmpty ? "Your bakery name" : $0.name } ?? "Your bakery")
                    .font(.nunito(18, .black))
                Text(subscriptions.renewalText).font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            }
            Spacer()
        }
        .crumbCard()
    }

    @ViewBuilder private var storefrontCard: some View {
        // Spec: Storefront is offered once a baker has 10+ orders logged.
        if orders.count >= 10 {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Get your own shop page").font(.nunito(17, .black))
                    Text("Storefront tier · instant quotes").font(.crumbLabel).opacity(0.9)
                }
                Spacer()
                Text("Soon").font(.crumbPill).padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(.white.opacity(0.25)))
            }
            .foregroundStyle(.white)
            .crumbCard(fill: Sprinkles.accent, shadow: false)
        }
    }

    private func link<Destination: View>(_ title: String, _ subtitle: String, count: Int? = nil, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.crumbBodyBold)
                    Text(subtitle).font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                }
                Spacer()
                if let count { Text("\(count)").font(.crumbLabelBold).foregroundStyle(Sprinkles.muted) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Sprinkles.muted)
            }
            .foregroundStyle(Sprinkles.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Products (pushed from More; the Pricing tab has its own stack)

struct ProductsListView: View {
    @Query(sort: \ProductTemplate.name) private var templates: [ProductTemplate]
    @Environment(\.modelContext) private var context
    @Environment(\.isReadOnly) private var isReadOnly
    @State private var pendingDelete: ProductTemplate?

    var body: some View {
        List {
            ForEach(templates) { t in
                NavigationLink(t.name) { ProductPricingView(template: t) }
                    .swipeActions {
                        if !isReadOnly {
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = t }
                        }
                    }
            }
        }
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
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle("Products")
    }
}

// MARK: - Customers

/// Add a customer without taking an order (e.g. a regular, or to save a birthday).
struct NewCustomerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var phone = ""
    @State private var email = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).textContentType(.name)
                    TextField("Phone (optional)", text: $phone).keyboardType(.phonePad)
                    TextField("Email (optional)", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                } footer: {
                    if name.trimmingCharacters(in: .whitespaces).isEmpty {
                        MissingHint("Add a name to save them.")
                    } else {
                        Text("You can add allergies and a birthday on their page.")
                    }
                }
            }
            .font(.crumbBody)
            .scrollContentBackground(.hidden)
            .background(Sprinkles.background)
            .navigationTitle("New customer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        context.insert(Customer(name: name.trimmingCharacters(in: .whitespaces), phone: phone, email: email))
                        try? context.save()
                        dismiss()
                    }
                    .fontWeight(.black)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct CustomersView: View {
    @Query(sort: \Customer.name) private var customers: [Customer]
    @State private var search = ""
    @State private var showNew = false

    var body: some View {
        List {
            if !upcomingBirthdays.isEmpty {
                Section("Birthdays in the next 30 days") {
                    ForEach(upcomingBirthdays) { c in
                        NavigationLink(c.name) { CustomerDetailView(customer: c) }
                    }
                }
            }
            Section {
                ForEach(filtered) { c in
                    NavigationLink { CustomerDetailView(customer: c) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(c.name).font(.crumbBodyBold)
                                Text("\(c.orders.count) orders").font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                            }
                            Spacer()
                            Text(Money.format(c.totalSpent)).font(.crumbBodyBold)
                        }
                    }
                }
            }
        }
        .overlay {
            if customers.isEmpty {
                ContentUnavailableView {
                    Label("No customers yet", systemImage: "person.2")
                } description: {
                    Text("They’re added when you take an order, or tap + to add one now.")
                }
            }
        }
        .searchable(text: $search)
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle("Customers")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showNew = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add customer")
            }
        }
        .sheet(isPresented: $showNew) { NewCustomerSheet() }
    }

    private var filtered: [Customer] {
        search.isEmpty ? customers : customers.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var upcomingBirthdays: [Customer] {
        let cal = Calendar.current
        return customers.filter { c in
            guard let b = c.birthday else { return false }
            let comps = cal.dateComponents([.month, .day], from: b)
            guard let next = cal.nextDate(after: cal.startOfDay(for: .now).addingTimeInterval(-1), matching: comps, matchingPolicy: .nextTime) else { return false }
            return next.timeIntervalSinceNow < 30 * 86400
        }
    }
}

struct CustomerDetailView: View {
    @Environment(\.isReadOnly) private var isReadOnly
    @Bindable var customer: Customer
    @Environment(\.modelContext) private var context
    @Query private var allCustomers: [Customer]
    @State private var hasBirthday = false

    var body: some View {
        // Deleted while on screen (account deleted, sync removed it): draw nothing.
        if customer.isAlive { content } else { Color.clear }
    }

    @ViewBuilder private var content: some View {
        Form {
            Section("Contact") {
                TextField("Name", text: $customer.name)
                TextField("Phone", text: $customer.phone).keyboardType(.phonePad)
                TextField("Email", text: $customer.email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
            }
            Section {
                TextField("e.g. tree nuts", text: $customer.allergies, axis: .vertical)
            } header: { Text("Allergies") } footer: {
                Text("Shown in pink whenever you take an order for them.")
            }
            Section {
                Toggle("Remind me", isOn: $hasBirthday)
                if hasBirthday {
                    DatePicker("Birthday", selection: Binding(get: { customer.birthday ?? .now }, set: { customer.birthday = $0 }), displayedComponents: .date)
                }
            } header: { Text("Birthday") } footer: {
                Text("Get a reminder a week before their birthday, a good time to offer a treat.")
            }
            Section("Notes") { TextField("Only you see these", text: $customer.notes, axis: .vertical) }
            Section("Orders · \(Money.format(customer.totalSpent)) spent") {
                ForEach(customer.orders.sorted { $0.pickupAt > $1.pickupAt }) { o in
                    HStack {
                        Text(o.title.isEmpty ? "Order" : o.title)
                        Spacer()
                        Text(o.pickupAt.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(Sprinkles.muted)
                    }
                }
            }
        }
        .disabled(isReadOnly)
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle(customer.shortName)
        .onAppear { hasBirthday = customer.birthday != nil }
        .onChange(of: hasBirthday) { _, on in if !on { customer.birthday = nil } else if customer.birthday == nil { customer.birthday = .now } }
        .onDisappear {
            customer.updatedAt = .now
            customer.needsSync = true
            try? context.save()
            BirthdayReminders.reschedule(customers: allCustomers)
        }
    }
}

// MARK: - Settings

struct BusinessProfileView: View {
    @Environment(\.isReadOnly) private var isReadOnly
    @Bindable var bakery: Bakery
    @State private var logoItem: PhotosPickerItem?
    @State private var showRemoveLogo = false

    var body: some View {
        Form {
            Section {
                TextField("Bakery name (e.g. Sweets by Sam)", text: $bakery.name)
                TextField("City", text: $bakery.city)
                TextField("Short bio (optional)", text: $bakery.bio, axis: .vertical)
                HStack(spacing: 14) {
                    if let data = bakery.logoData, let img = UIImage(data: data) {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: 48, height: 48)
                            .clipShape(Circle())
                    }
                    PhotosPicker(bakery.logoData == nil ? "Add logo" : "Change logo", selection: $logoItem, matching: .images)
                }
                if bakery.logoData != nil {
                    Button("Remove logo", role: .destructive) { showRemoveLogo = true }
                        .foregroundStyle(Sprinkles.danger)
                }
            } header: { Text("Bakery") } footer: {
                FieldHints([("Shown on", "the top of your quotes, invoices and receipts, and at the end of payment requests.")])
            }
            Section {
                ForEach(PaymentMethod.allCases.filter { $0 != .cash && $0 != .card && $0 != .other }) { m in
                    LabeledContent(m.title) {
                        TextField(m == .venmo ? "@username" : m == .cashApp ? "$cashtag" : "Phone or email", text: Binding(
                            get: { bakery.paymentHandles[m.title] ?? "" },
                            set: { bakery.paymentHandles[m.title] = $0.isEmpty ? nil : $0 }
                        ))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(m == .zelle ? .emailAddress : .default)
                    }
                }
            } header: { Text("Payment handles") } footer: {
                Text("With or without the @ or $ is fine, and so is a pasted link. Used in payment requests and printed on quotes and invoices.")
            }
        }
        .disabled(isReadOnly)
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle("Business profile")
        .onChange(of: logoItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self) {
                    bakery.logoData = ImageDownscaler.jpeg(from: data, maxDimension: 512)
                }
                logoItem = nil   // so picking the same photo again still works
            }
        }
        .alert("Remove your logo?", isPresented: $showRemoveLogo) {
            Button("Remove", role: .destructive) { bakery.logoData = nil }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your quotes, invoices and receipts will show just your bakery name. You can add a logo again any time.")
        }
        .onDisappear { bakery.updatedAt = .now; bakery.needsSync = true }
    }
}

struct DepositSettingsView: View {
    @Environment(\.isReadOnly) private var isReadOnly
    @Bindable var bakery: Bakery

    var body: some View {
        Form {
            Section {
                PercentField(title: "Default deposit", value: $bakery.depositPctDefault)
                Stepper("Balance reminder \(bakery.balanceReminderDays) days before pickup", value: $bakery.balanceReminderDays, in: 0...14)
            } footer: {
                FieldHints([
                    ("Default deposit", "The share of the price you ask for up front to hold the date. Many bakers ask 25–50%. You can change it on any order."),
                    ("Balance reminder", "When Crumblebake reminds you to collect the rest."),
                    ("Also", "a “pickup tomorrow” reminder the evening before, and a nudge if a quoted deposit hasn’t come in after 2 days."),
                ])
            }
            Section {
                Button("Allow notifications") { Task { await ReminderScheduler.requestAuthorization() } }
            } footer: {
                Text("Reminders only show up if Crumblebake is allowed to send notifications.")
            }
        }
        .disabled(isReadOnly)
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle("Deposits")
        .onDisappear { bakery.updatedAt = .now; bakery.needsSync = true }
    }
}

struct CapacitySettingsView: View {
    @Environment(\.isReadOnly) private var isReadOnly
    @Query private var rules: [CapacityRule]
    @Environment(\.modelContext) private var context

    var body: some View {
        Form {
            Section {
                limitRow("Orders per day", scope: .day)
                limitRow("Orders per week", scope: .week)
            } footer: {
                FieldHints([
                    ("Limits", "The most orders you want on one day or in one week. When a new order would go over, Crumblebake warns you. It never blocks you."),
                    ("Tip", "Most bakers only need orders per day. Tap − down to “No limit” to turn one off."),
                ])
            }
            Section {
                unitsRow("Capacity units per day", scope: .day)
                unitsRow("Capacity units per week", scope: .week)
            } header: { Text("Capacity units (optional)") } footer: {
                FieldHints([
                    ("When to use", "If some orders are much bigger than others, count them by size instead of one each."),
                    ("How", "Give each product size a number in Edit product: a regular cake or pie 1, a two-tier cake 2, a dozen cookies or rolls 0.5. Then set how many units fit in a day."),
                ])
            }
        }
        .disabled(isReadOnly)
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle("Capacity")
    }

    private func rule(_ scope: CapacityScope) -> CapacityRule {
        if let r = rules.first(where: { $0.scope == scope }) { return r }
        let r = CapacityRule(scope: scope)
        context.insert(r)
        return r
    }

    private func limitRow(_ title: String, scope: CapacityScope) -> some View {
        let r = rules.first { $0.scope == scope }
        return Stepper(value: Binding(
            get: { r?.limitOrders ?? 0 },
            set: { let rr = rule(scope); rr.limitOrders = $0 == 0 ? nil : $0; rr.updatedAt = .now; rr.needsSync = true }
        ), in: 0...100) {
            HStack {
                Text(title)
                Spacer()
                Text(r?.limitOrders.map(String.init) ?? "No limit").font(.crumbBodyBold)
            }
        }
    }

    private func unitsRow(_ title: String, scope: CapacityScope) -> some View {
        let r = rules.first { $0.scope == scope }
        return NumberBox(
            value: Binding(
                get: { r?.limitUnits },
                set: { let rr = rule(scope); rr.limitUnits = $0; rr.updatedAt = .now; rr.needsSync = true }
            ),
            placeholder: "No limit", title: title
        )
    }
}

struct BackupView: View {
    @Environment(SyncService.self) private var sync
    @Query(sort: \Order.pickupAt) private var orders: [Order]
    @Query(sort: \Customer.name) private var customers: [Customer]

    var body: some View {
        Form {
            Section {
                LabeledContent("Status", value: sync.statusText)
                Button("Sync now") { Task { await sync.syncNow() } }
                    .disabled(!sync.isConfigured)
            } header: { Text("Cloud backup") } footer: {
                Text("Your order book lives on this device and is backed up to Crumblebake’s cloud. Sign in with Apple (Settings › Account) to use it on more devices.")
            }
            Section {
                ShareLink("Export orders (CSV)", item: CSVFile(name: "crumblebake-orders.csv", text: CSVExporter.orders(orders)), preview: SharePreview("crumblebake-orders.csv"))
                ShareLink("Export customers (CSV)", item: CSVFile(name: "crumblebake-customers.csv", text: CSVExporter.customers(customers)), preview: SharePreview("crumblebake-customers.csv"))
            } header: { Text("Export") } footer: {
                Text("A spreadsheet of everything, for taxes or your own records. Opens in Numbers, Excel or Google Sheets.")
            }
        }
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle("Backup & export")
    }
}
