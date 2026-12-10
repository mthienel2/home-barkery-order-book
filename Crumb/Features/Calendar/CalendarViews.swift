import SwiftUI

enum CalendarMode: String, CaseIterable { case month = "Month", week = "Week", day = "Day" }

/// Week view: each day with its load against the daily limit and its orders.
struct WeekView: View {
    @Binding var anchor: Date
    let orders: [Order]
    let planner: CapacityPlanner
    var onOpenDay: (Date) -> Void

    private let cal = Calendar.current

    private var days: [Date] {
        guard let week = cal.dateInterval(of: .weekOfYear, for: anchor) else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: week.start) }
    }

    var body: some View {
        let week = planner.weekLoad(containing: anchor)
        VStack(spacing: 12) {
            PeriodHeader(
                title: weekTitle,
                subtitle: week.limitOrders.map { "\(week.orders) of \($0) orders" } ?? "\(week.orders) orders",
                onPrevious: { shift(-7) }, onNext: { shift(7) }
            )
            ForEach(days, id: \.self) { day in
                dayCard(day)
            }
        }
    }

    private var weekTitle: String {
        guard let first = days.first, let last = days.last else { return "" }
        return "\(first.formatted(.dateTime.month(.abbreviated).day())) – \(last.formatted(.dateTime.month(.abbreviated).day()))"
    }

    private func shift(_ days: Int) {
        if let d = cal.date(byAdding: .day, value: days, to: anchor) { anchor = d }
    }

    private func dayCard(_ day: Date) -> some View {
        let load = planner.dayLoad(day)
        let state = planner.state(of: day)
        let dayOrders = orders.filter { cal.isDate($0.pickupAt, inSameDayAs: day) && $0.status != .cancelled }
        return VStack(alignment: .leading, spacing: 10) {
            Button { onOpenDay(cal.startOfDay(for: day)) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                        Text(day.formatted(.dateTime.day())).font(.nunito(22, .black))
                    }
                    .frame(width: 44, alignment: .leading)
                    LoadBar(load: load, state: state)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Sprinkles.muted)
                }
                .foregroundStyle(cal.isDateInToday(day) ? Sprinkles.accent : Sprinkles.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ForEach(dayOrders) { order in
                NavigationLink(value: order) {
                    HStack(spacing: 10) {
                        Text(order.pickupAt.formatted(date: .omitted, time: .shortened))
                            .font(.crumbLabelBold)
                            .frame(width: 72, alignment: .leading)
                        Text(order.customer?.shortName ?? "—").font(.crumbBodyBold).lineLimit(1)
                        Text(order.title).font(.crumbLabel).foregroundStyle(Sprinkles.muted).lineLimit(1)
                        Spacer(minLength: 4)
                        let badge = order.badge()
                        Pill(text: badge.text, style: badge.style)
                    }
                    .foregroundStyle(Sprinkles.ink)
                    .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
            }
        }
        .crumbCard(vertical: 12, horizontal: 16)
    }
}

/// Horizontal bar showing a day's orders against its limit.
struct LoadBar: View {
    let load: CapacityPlanner.Load
    let state: CapacityPlanner.DayState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Sprinkles.track)
                    if state != .blocked {
                        Capsule()
                            .fill(state == .full ? Sprinkles.accent : Sprinkles.fullDay)
                            .frame(width: geo.size.width * fraction)
                    }
                }
            }
            .frame(height: 10)
            Text(label).font(.crumbCaption).foregroundStyle(state == .full ? Sprinkles.accent : Sprinkles.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var fraction: CGFloat {
        guard let limit = load.limitOrders, limit > 0 else { return load.orders > 0 ? 0.5 : 0 }
        return min(1, CGFloat(load.orders) / CGFloat(limit))
    }

    private var label: String {
        if state == .blocked { return "Blocked" }
        if let limit = load.limitOrders {
            if state == .full { return "Full · \(load.orders) of \(limit)" }
            let left = max(0, limit - load.orders)
            return "\(load.orders) of \(limit) · \(left) \(left == 1 ? "spot" : "spots") left"
        }
        return load.orders == 1 ? "1 order" : "\(load.orders) orders"
    }
}

/// Day view: a pickup timeline (spec: "day view as a pickup timeline").
struct DayTimelineView: View {
    @Binding var day: Date
    let orders: [Order]
    let planner: CapacityPlanner

    private let cal = Calendar.current

    private var dayOrders: [Order] {
        orders.filter { cal.isDate($0.pickupAt, inSameDayAs: day) && $0.status != .cancelled }
            .sorted { $0.pickupAt < $1.pickupAt }
    }

    var body: some View {
        let load = planner.dayLoad(day)
        let state = planner.state(of: day)
        VStack(alignment: .leading, spacing: 12) {
            PeriodHeader(
                title: day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()),
                subtitle: nil,
                onPrevious: { shift(-1) }, onNext: { shift(1) }
            )
            LoadBar(load: load, state: state)
                .crumbCard(vertical: 12, horizontal: 16)

            if dayOrders.isEmpty {
                Text(state == .blocked ? "Blocked off." : "No pickups this day.")
                    .font(.crumbBody)
                    .foregroundStyle(Sprinkles.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .crumbCard()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(dayOrders.enumerated()), id: \.element.id) { index, order in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(order.pickupAt.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))
                                    .font(.nunito(16, .black))
                                Text(order.pickupAt.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))).filter { $0.isLetter })
                                    .font(.nunito(11)).foregroundStyle(Sprinkles.muted)
                            }
                            .frame(width: 48, alignment: .trailing)
                            VStack(spacing: 0) {
                                Circle().fill(Sprinkles.accent).frame(width: 12, height: 12).padding(.top, 6)
                                if index < dayOrders.count - 1 {
                                    Rectangle().fill(Sprinkles.outline).frame(width: 2).frame(maxHeight: .infinity)
                                }
                            }
                            .frame(width: 12)
                            NavigationLink(value: order) { TimelineCard(order: order) }
                                .buttonStyle(.plain)
                                .padding(.bottom, 12)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func shift(_ days: Int) {
        if let d = cal.date(byAdding: .day, value: days, to: day) { day = cal.startOfDay(for: d) }
    }
}

private struct TimelineCard: View {
    let order: Order

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(order.customer?.shortName ?? "No customer").font(.crumbBodyBold)
                Spacer()
                let badge = order.badge()
                Pill(text: badge.text, style: badge.style)
            }
            Text(order.title).font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            if order.fulfillment == .delivery {
                Label(order.address.isEmpty ? "Delivery" : order.address, systemImage: "car")
                    .font(.crumbCaption).foregroundStyle(Sprinkles.muted)
            }
            if !order.allergens.isEmpty {
                Text("Allergens: " + order.allergens.joined(separator: ", "))
                    .font(.crumbCaption).foregroundStyle(Sprinkles.dueFG)
            }
        }
        .foregroundStyle(Sprinkles.ink)
        .crumbCard(vertical: 12, horizontal: 14)
    }
}

struct PeriodHeader: View {
    let title: String
    let subtitle: String?
    var onPrevious: () -> Void
    var onNext: () -> Void

    var body: some View {
        HStack {
            arrow("chevron.left", label: "Previous", action: onPrevious)
            Spacer()
            VStack(spacing: 2) {
                Text(title).font(.nunito(17, .black))
                if let subtitle { Text(subtitle).font(.crumbCaption).foregroundStyle(Sprinkles.muted) }
            }
            Spacer()
            arrow("chevron.right", label: "Next", action: onNext)
        }
    }

    private func arrow(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .black))
                .foregroundStyle(Sprinkles.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Sprinkles.track))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
