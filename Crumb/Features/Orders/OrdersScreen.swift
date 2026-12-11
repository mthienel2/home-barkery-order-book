import SwiftUI
import SwiftData

/// Mockup: project/AppOrders.dc.html — search, filter chips, "Needs a reply" then grouped by pickup day.
/// iPhone: list pushes detail. iPad (regular width): list beside detail.
struct OrdersScreen: View {
    var onNewOrder: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query(sort: \Order.pickupAt) private var orders: [Order]
    @State private var search = ""
    @State private var filter: OrderFilter = .all
    @State private var selected: Order?

    var body: some View {
        if sizeClass == .regular {
            HStack(spacing: 0) {
                list(selection: $selected)
                    .frame(width: 400)
                Rectangle().fill(Sprinkles.divider).frame(width: 1).ignoresSafeArea()
                NavigationStack {
                    Group {
                        if let selected {
                            OrderDetailView(order: selected)
                        } else {
                            ContentUnavailableView("Pick an order", systemImage: "birthday.cake", description: Text("Its details show up here."))
                                .font(.crumbBody)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .id(selected?.id)
            }
            // Not crumbScreen(): the list and the detail each clear the tab bar themselves.
            .font(.crumbBody)
            .foregroundStyle(Sprinkles.ink)
            .background(Sprinkles.background.ignoresSafeArea())
        } else {
            NavigationStack {
                list(selection: nil)
                    .navigationDestination(for: Order.self) { OrderDetailView(order: $0) }
                    .toolbar(.hidden, for: .navigationBar)
            }
        }
    }

    // MARK: List

    private func list(selection: Binding<Order?>?) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ScreenHeader(title: "Orders", subtitle: subtitle) {
                    Button("+ New", action: onNewOrder)
                        .buttonStyle(CompactAccentButtonStyle())
                        .accessibilityLabel("New order")
                }
                VStack(spacing: 14) {
                    searchField
                    filterChips
                    if sections.isEmpty {
                        Text(orders.isEmpty ? "No orders yet. Tap + New to log one." : "Nothing matches.")
                            .font(.crumbBody)
                            .foregroundStyle(Sprinkles.muted)
                            .padding(.top, 32)
                    }
                    ForEach(sections, id: \.title) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(section.title)
                                .font(.nunito(14, .black))
                                .foregroundStyle(Sprinkles.muted)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(section.orders) { order in
                                row(order, selection: selection)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .crumbScreen()
    }

    @ViewBuilder
    private func row(_ order: Order, selection: Binding<Order?>?) -> some View {
        if let selection {
            Button { selection.wrappedValue = order } label: {
                OrderRow(order: order)
                    .overlay(
                        RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous)
                            .strokeBorder(selection.wrappedValue?.id == order.id ? Sprinkles.accent : .clear, lineWidth: 2)
                    )
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: order) { OrderRow(order: order) }
                .buttonStyle(.plain)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Sprinkles.muted)
            TextField("Search orders", text: $search)
                .font(.crumbBody)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: Sprinkles.minTouch)
        .background(Capsule().fill(Sprinkles.card))
        .overlay(Capsule().strokeBorder(Sprinkles.outline, lineWidth: 1.5))
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(OrderFilter.allCases) { f in
                    Chip(title: f.title, count: f == .all ? nil : count(for: f), isSelected: filter == f) { filter = f }
                }
            }
        }
    }

    // MARK: Data

    private var subtitle: String {
        let open = orders.filter { $0.status.isOpen }
        let owed = open.filter { $0.status != .inquiry && $0.status != .quoted }.reduce(Decimal(0)) { $0 + $1.balanceDue }
        return "\(open.count) open · \(Money.format(owed)) owed"
    }

    private func count(for f: OrderFilter) -> Int { orders.filter(f.matches).count }

    private var filtered: [Order] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return orders.filter(filter.matches).filter { order in
            q.isEmpty
            || (order.customer?.name.lowercased().contains(q) ?? false)
            || order.title.lowercased().contains(q)
        }
    }

    struct OrderSection { let title: String; let orders: [Order] }

    private var sections: [OrderSection] {
        let cal = Calendar.current
        let list = filtered
        var result: [OrderSection] = []
        let inquiries = list.filter(\.status.needsReply)
        if !inquiries.isEmpty { result.append(OrderSection(title: "Needs a reply", orders: inquiries)) }

        let rest = list.filter { !$0.status.needsReply }
        let showPast = filter == .past
        let byDay = Dictionary(grouping: rest) { cal.startOfDay(for: $0.pickupAt) }
        let days = byDay.keys.sorted(by: showPast ? (>) : (<))
        for day in days {
            let title: String
            if cal.isDateInToday(day) { title = "Today, " + day.formatted(.dateTime.month(.abbreviated).day()) }
            else if cal.isDateInTomorrow(day) { title = "Tomorrow, " + day.formatted(.dateTime.month(.abbreviated).day()) }
            else { title = day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
            result.append(OrderSection(title: title, orders: byDay[day]!.sorted { $0.pickupAt < $1.pickupAt }))
        }
        return result
    }
}

enum OrderFilter: String, CaseIterable, Identifiable {
    case all, inquiries, unpaid, thisWeek, past
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .inquiries: "Inquiries"
        case .unpaid: "Unpaid"
        case .thisWeek: "This week"
        case .past: "Past"
        }
    }

    func matches(_ order: Order) -> Bool {
        let cal = Calendar.current
        switch self {
        case .all:
            return order.status.isOpen
        case .inquiries:
            return order.status == .inquiry
        case .unpaid:
            return order.status.isOpen && ![.inquiry, .quoted].contains(order.status) && order.balanceDue > 0
        case .thisWeek:
            return order.status.isOpen && cal.isDate(order.pickupAt, equalTo: .now, toGranularity: .weekOfYear)
        case .past:
            return !order.status.isOpen
        }
    }
}
