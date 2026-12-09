import Foundation

/// Answers "how full is this day / week?" from orders, capacity rules and blocked days.
/// Pure logic over plain values so it is easy to test and reuse in the Phase 2 availability view.
struct CapacityPlanner {
    struct Limits {
        var perDayOrders: Int?
        var perDayUnits: Decimal?
        var perWeekOrders: Int?
        var perWeekUnits: Decimal?
        /// weekday (1 = Sun … 7 = Sat) → order limit override
        var weekdayOrders: [Int: Int] = [:]
    }

    struct Booking {
        var date: Date
        var units: Decimal
    }

    enum DayState: Equatable { case empty, hasOrders, full, blocked }

    struct Load: Equatable {
        var orders: Int
        var units: Decimal
        var limitOrders: Int?
        var limitUnits: Decimal?

        var isFull: Bool {
            if let limitOrders, orders >= limitOrders { return true }
            if let limitUnits, units >= limitUnits { return true }
            return false
        }

        var spotsLeft: Int? { limitOrders.map { max(0, $0 - orders) } }
    }

    var limits: Limits
    var bookings: [Booking]
    var blockedDays: Set<Date>
    var calendar: Calendar = .current

    init(limits: Limits, bookings: [Booking], blockedDays: [Date], calendar: Calendar = .current) {
        self.limits = limits
        self.bookings = bookings
        self.calendar = calendar
        self.blockedDays = Set(blockedDays.map { calendar.startOfDay(for: $0) })
    }

    func isBlocked(_ day: Date) -> Bool { blockedDays.contains(calendar.startOfDay(for: day)) }

    func dayLoad(_ day: Date) -> Load {
        let todays = bookings.filter { calendar.isDate($0.date, inSameDayAs: day) }
        let weekday = calendar.component(.weekday, from: day)
        return Load(
            orders: todays.count,
            units: todays.reduce(0) { $0 + $1.units },
            limitOrders: limits.weekdayOrders[weekday] ?? limits.perDayOrders,
            limitUnits: limits.perDayUnits
        )
    }

    func weekLoad(containing day: Date) -> Load {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: day) else {
            return Load(orders: 0, units: 0, limitOrders: limits.perWeekOrders, limitUnits: limits.perWeekUnits)
        }
        let inWeek = bookings.filter { week.contains($0.date) }
        return Load(
            orders: inWeek.count,
            units: inWeek.reduce(0) { $0 + $1.units },
            limitOrders: limits.perWeekOrders,
            limitUnits: limits.perWeekUnits
        )
    }

    func state(of day: Date) -> DayState {
        if isBlocked(day) { return .blocked }
        let load = dayLoad(day)
        if load.isFull { return .full }
        return load.orders > 0 ? .hasOrders : .empty
    }

    enum Warning: Equatable {
        case blocked
        case dayFull(limit: Int)
        case weekFull(limit: Int)
        case dayUnitsFull
        case weekUnitsFull
    }

    /// Warnings for adding one more booking of `units` on `day`.
    func warnings(adding units: Decimal, on day: Date) -> [Warning] {
        var result: [Warning] = []
        if isBlocked(day) { result.append(.blocked) }
        let d = dayLoad(day)
        if let limit = d.limitOrders, d.orders + 1 > limit { result.append(.dayFull(limit: limit)) }
        if let limit = d.limitUnits, d.units + units > limit { result.append(.dayUnitsFull) }
        let w = weekLoad(containing: day)
        if let limit = w.limitOrders, w.orders + 1 > limit { result.append(.weekFull(limit: limit)) }
        if let limit = w.limitUnits, w.units + units > limit { result.append(.weekUnitsFull) }
        return result
    }
}

extension CapacityPlanner {
    /// Builds a planner from SwiftData models, ignoring cancelled orders and (optionally) one order being edited.
    init(orders: [Order], rules: [CapacityRule], blackouts: [BlackoutDate], excluding excluded: Order? = nil, calendar: Calendar = .current) {
        var limits = Limits()
        for rule in rules {
            switch rule.scope {
            case .day:
                limits.perDayOrders = rule.limitOrders
                limits.perDayUnits = rule.limitUnits
            case .week:
                limits.perWeekOrders = rule.limitOrders
                limits.perWeekUnits = rule.limitUnits
            case .weekday:
                if let wd = rule.weekday, let limit = rule.limitOrders { limits.weekdayOrders[wd] = limit }
            }
        }
        let bookings = orders
            .filter { $0.status != .cancelled && $0.id != excluded?.id }
            .map { Booking(date: $0.pickupAt, units: $0.capacityUnits) }
        self.init(limits: limits, bookings: bookings, blockedDays: blackouts.map(\.date), calendar: calendar)
    }
}
