import SwiftUI
import SwiftData

/// Mockup: project/AppToday.dc.html
struct TodayView: View {
    var onNewOrder: () -> Void
    var onOpenCalendar: () -> Void

    @Query(sort: \Order.pickupAt) private var orders: [Order]
    @Query private var rules: [CapacityRule]
    @Query private var blackouts: [BlackoutDate]

    private let calendar = Calendar.current

    private var todaysPickups: [Order] {
        orders.filter { calendar.isDateInToday($0.pickupAt) && $0.status != .cancelled && $0.status != .inquiry }
    }

    private var openOrders: [Order] { orders.filter { $0.status.isOpen && $0.status != .inquiry } }

    private var owed: (amount: Decimal, count: Int) {
        let unpaid = openOrders.filter { $0.status != .quoted && $0.balanceDue > 0 }
        return (unpaid.reduce(0) { $0 + $1.balanceDue }, unpaid.count)
    }

    private var monthStats: (revenue: Decimal, count: Int) {
        let inMonth = orders.filter {
            calendar.isDate($0.pickupAt, equalTo: .now, toGranularity: .month) &&
            [.confirmed, .inProgress, .ready, .completed].contains($0.status)
        }
        return (inMonth.reduce(0) { $0 + $1.total }, inMonth.count)
    }

    private var planner: CapacityPlanner { CapacityPlanner(orders: orders, rules: rules, blackouts: blackouts) }

    /// Top 3 products this month by number of orders (confirmed or later).
    private var topProducts: [TopProductsCard.Row] {
        let inMonth = orders.filter {
            calendar.isDate($0.pickupAt, equalTo: .now, toGranularity: .month) &&
            [.confirmed, .inProgress, .ready, .completed].contains($0.status)
        }
        let groups = Dictionary(grouping: inMonth) { o in o.items.first?.product?.name ?? (o.title.isEmpty ? "Other" : o.title) }
        return groups
            .map { TopProductsCard.Row(name: $0.key, count: $0.value.count, revenue: $0.value.reduce(0) { $0 + $1.total }) }
            .sorted { ($0.count, $0.revenue) > ($1.count, $1.revenue) }
            .prefix(3)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: "Today", subtitle: subtitle) {
                        Button("+ New", action: onNewOrder)
                            .buttonStyle(CompactAccentButtonStyle())
                            .accessibilityLabel("New order")
                    }
                    VStack(spacing: 14) {
                        Button(action: onOpenCalendar) { WeekLoadCard(planner: planner) }
                            .buttonStyle(.plain)

                        HStack(spacing: 12) {
                            StatCard(label: "Owed to you", value: Money.format(owed.amount), detail: "\(owed.count) \(owed.count == 1 ? "balance" : "balances")")
                            StatCard(label: "\(Date.now.formatted(.dateTime.month(.wide))) so far", value: Money.format(monthStats.revenue), detail: "\(monthStats.count) orders", mint: true)
                        }

                        if !topProducts.isEmpty {
                            TopProductsCard(rows: topProducts)
                        }

                        VStack(spacing: 10) {
                            SectionTitle(text: "Pickups today")
                            if todaysPickups.isEmpty {
                                EmptyPickups(onNewOrder: onNewOrder, hasAnyOrders: !orders.isEmpty)
                            } else {
                                ForEach(todaysPickups) { order in
                                    NavigationLink(value: order) { OrderRow(order: order) }
                                        .buttonStyle(.plain)
                                }
                            }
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
            .navigationDestination(for: Order.self) { OrderDetailView(order: $0) }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var subtitle: String {
        let n = todaysPickups.count
        return "\(Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) · \(n) \(n == 1 ? "pickup" : "pickups")"
    }
}

struct WeekLoadCard: View {
    let planner: CapacityPlanner
    private let calendar = Calendar.current

    private var days: [Date] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
    }

    var body: some View {
        let week = planner.weekLoad(containing: .now)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Week load").font(.nunito(14, .extraBold))
                Spacer()
                Text(week.limitOrders.map { "\(week.orders) of \($0) orders" } ?? "\(week.orders) orders")
                    .font(.nunito(14))
                    .foregroundStyle(Sprinkles.muted)
            }
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in
                    let load = planner.dayLoad(day)
                    let state = planner.state(of: day)
                    VStack(spacing: 6) {
                        Text("\(load.orders)")
                            .font(.nunito(13, .black))
                            .foregroundStyle(state == .full ? .white : Sprinkles.ink)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill(for: state)))
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.nunito(11))
                            .foregroundStyle(Sprinkles.muted)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide))): \(load.orders) orders\(state == .full ? ", full" : "")")
                }
            }
        }
        .foregroundStyle(Sprinkles.ink)
        .crumbCard()
    }

    private func fill(for state: CapacityPlanner.DayState) -> Color {
        switch state {
        case .full: Sprinkles.accent
        case .hasOrders: Sprinkles.softPink
        case .empty, .blocked: Sprinkles.track
        }
    }
}

struct StatCard: View {
    let label: String
    let value: String
    let detail: String
    var mint = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.crumbCaption)
                .foregroundStyle(mint ? Sprinkles.onMint : Sprinkles.muted)
            Text(value).font(.bigNumber(28)).padding(.top, 6)
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(detail).font(.crumbCaption).padding(.top, 2)
                .foregroundStyle(mint ? Sprinkles.onMint : Sprinkles.muted)
        }
        .foregroundStyle(mint ? Sprinkles.onMint : Sprinkles.ink)
        .crumbCard(fill: mint ? Sprinkles.mint : Sprinkles.card, shadow: !mint)
        .accessibilityElement(children: .combine)
    }
}

private struct EmptyPickups: View {
    let onNewOrder: () -> Void
    let hasAnyOrders: Bool

    var body: some View {
        VStack(spacing: 12) {
            Text(hasAnyOrders ? "No pickups today. Enjoy the quiet oven." : "Log your next order")
                .font(.crumbBodyBold)
            if !hasAnyOrders {
                Text("Paste the details from a DM and Crumblebake will price it for you.")
                    .font(.crumbLabel)
                    .foregroundStyle(Sprinkles.muted)
                    .multilineTextAlignment(.center)
                Button("New order", action: onNewOrder).buttonStyle(PrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .crumbCard(padding: 20)
    }
}

struct TopProductsCard: View {
    struct Row: Hashable { let name: String; let count: Int; let revenue: Decimal }
    let rows: [Row]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Top this month").font(.nunito(14, .extraBold))
            ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                HStack(spacing: 10) {
                    Text("\(index + 1)")
                        .font(.nunito(13, .black))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(index == 0 ? Sprinkles.softPink : Sprinkles.track))
                    Text(row.name).font(.crumbBodyBold).lineLimit(1)
                    Spacer()
                    Text("\(row.count) · \(Money.format(row.revenue))").font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(Sprinkles.ink)
        .crumbCard()
    }
}
