import SwiftUI
import SwiftData

/// Mockup: project/AppCalendar.dc.html — month grid shaded by load (has orders, full, blocked)
/// and the selected day's pickups, plus a week view (load per day) and a day view (pickup timeline).
/// iPad: grid beside the day list.
struct CalendarScreen: View {
    var onNewOrder: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.modelContext) private var context
    @Query(sort: \Order.pickupAt) private var orders: [Order]
    @Query private var rules: [CapacityRule]
    @Query private var blackouts: [BlackoutDate]

    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var mode: CalendarMode = .month

    private let cal = Calendar.current
    private var planner: CapacityPlanner { CapacityPlanner(orders: orders, rules: rules, blackouts: blackouts) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: "Calendar", subtitle: capacitySubtitle) {
                        Button("+ New", action: onNewOrder)
                            .buttonStyle(CompactAccentButtonStyle())
                            .accessibilityLabel("New order")
                    }
                    PillSegmented(options: CalendarMode.allCases, selection: $mode) { $0.rawValue }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                    Group {
                        switch mode {
                        case .month:
                            if sizeClass == .regular {
                                HStack(alignment: .top, spacing: 20) {
                                    VStack(spacing: 10) { monthCard; legend }.frame(maxWidth: 460)
                                    dayList.frame(maxWidth: .infinity)
                                }
                            } else {
                                VStack(spacing: 14) { monthCard; legend; dayList }
                            }
                        case .week:
                            WeekView(anchor: $selectedDay, orders: orders, planner: planner) { day in
                                selectedDay = day
                                mode = .day
                            }
                        case .day:
                            DayTimelineView(day: $selectedDay, orders: orders, planner: planner)
                        }
                    }
                    .frame(maxWidth: mode == .month ? .infinity : 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
            .crumbScreen()
            .navigationDestination(for: Order.self) { OrderDetailView(order: $0) }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var capacitySubtitle: String {
        let day = rules.first { $0.scope == .day }?.limitOrders
        let week = rules.first { $0.scope == .week }?.limitOrders
        let parts = [day.map { "\($0) a day" }, week.map { "\($0) a week" }].compactMap { $0 }
        return parts.isEmpty ? "No capacity limits set" : "Capacity: " + parts.joined(separator: " · ")
    }

    // MARK: Month grid

    private var monthCard: some View {
        VStack(spacing: 12) {
            HStack {
                navButton("chevron.left", label: "Previous month") { shiftMonth(-1) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.nunito(17, .black))
                Spacer()
                navButton("chevron.right", label: "Next month") { shiftMonth(1) }
            }
            let symbols = weekdaySymbols
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, s in
                    Text(s).font(.nunito(11, .bold)).foregroundStyle(Sprinkles.muted)
                }
                ForEach(Array(gridDays.enumerated()), id: \.offset) { _, day in
                    if let day { dayCell(day) } else { Color.clear.frame(height: 40) }
                }
            }
        }
        .crumbCard()
    }

    private func navButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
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

    private func dayCell(_ day: Date) -> some View {
        let state = planner.state(of: day)
        let selected = cal.isDate(day, inSameDayAs: selectedDay)
        let fill: Color = selected ? Sprinkles.accent : {
            switch state {
            case .hasOrders: Sprinkles.softPink
            case .full: Sprinkles.fullDay
            case .blocked: Sprinkles.track
            case .empty: Sprinkles.card
            }
        }()
        return Button { selectedDay = day } label: {
            Text("\(cal.component(.day, from: day))")
                .font(.nunito(14, selected || cal.isDateInToday(day) ? .black : .bold))
                .foregroundStyle(selected ? .white : (state == .blocked ? Sprinkles.muted : Sprinkles.ink))
                .strikethrough(state == .blocked && !selected)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Circle().fill(fill))
                .overlay(Circle().strokeBorder(cal.isDateInToday(day) && !selected ? Sprinkles.accent : .clear, lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(stateLabel(state))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func stateLabel(_ s: CapacityPlanner.DayState) -> String {
        switch s {
        case .empty: "no orders"
        case .hasOrders: "has orders"
        case .full: "full"
        case .blocked: "blocked"
        }
    }

    private var legend: some View {
        HStack(spacing: 8) {
            Pill(text: "Has orders", style: .pink)
            Text("Full").font(.crumbPill).padding(.vertical, 4).padding(.horizontal, 10)
                .background(Capsule().fill(Sprinkles.fullDay)).foregroundStyle(Sprinkles.ink)
            Pill(text: "Blocked", style: .neutral)
            Spacer()
        }
    }

    private var weekdaySymbols: [String] {
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var gridDays: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        let firstWeekday = cal.component(.weekday, from: month)
        let leading = (firstWeekday - cal.firstWeekday + 7) % 7
        let days = range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: month) }
        return Array(repeating: nil, count: leading) + days
    }

    private func shiftMonth(_ delta: Int) {
        if let m = cal.date(byAdding: .month, value: delta, to: month) { month = m }
    }

    // MARK: Selected day

    private var dayOrders: [Order] {
        orders.filter { cal.isDate($0.pickupAt, inSameDayAs: selectedDay) && $0.status != .cancelled }
    }

    private var dayList: some View {
        let load = planner.dayLoad(selectedDay)
        let state = planner.state(of: selectedDay)
        let blackout = blackouts.first { cal.isDate($0.date, inSameDayAs: selectedDay) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(text: selectedDay.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                Spacer()
                Text(dayStatus(load: load, state: state))
                    .font(.crumbLabelBold)
                    .foregroundStyle(state == .full ? Sprinkles.accent : Sprinkles.muted)
                    .fixedSize()
            }
            ForEach(dayOrders) { order in
                NavigationLink(value: order) { OrderRow(order: order) }.buttonStyle(.plain)
            }
            if dayOrders.isEmpty {
                Text(state == .blocked ? "Blocked off\(blackout.map { $0.reason.isEmpty ? "" : " · \($0.reason)" } ?? "")" : "No pickups.")
                    .font(.crumbBody)
                    .foregroundStyle(Sprinkles.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .crumbCard()
            }
            Button(blackout == nil ? "Block this day" : "Unblock this day") { toggleBlock(blackout) }
                .font(.crumbLabelBold)
                .foregroundStyle(Sprinkles.link)
                .frame(minHeight: Sprinkles.minTouch)
        }
    }

    private func dayStatus(load: CapacityPlanner.Load, state: CapacityPlanner.DayState) -> String {
        if state == .blocked { return "Blocked" }
        guard let limit = load.limitOrders else { return "\(load.orders) orders" }
        return state == .full ? "Full · \(load.orders) of \(limit)" : "\(load.orders) of \(limit)"
    }

    private func toggleBlock(_ existing: BlackoutDate?) {
        if let existing {
            context.insert(PendingDeletion(table: "blackout_dates", rowID: existing.id))
            context.delete(existing)
        } else {
            context.insert(BlackoutDate(date: selectedDay))
        }
        try? context.save()
    }
}
