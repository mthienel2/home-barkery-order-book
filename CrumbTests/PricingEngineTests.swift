import XCTest
@testable import Crumb

/// Runs the shared pricing cases (shared/pricing-cases.json). The Phase 2 TypeScript
/// pricing function must pass the same file, so a shop quote can never disagree with the app.
final class PricingEngineTests: XCTestCase {
    struct CaseFile: Decodable { let cases: [Case] }
    struct Case: Decodable {
        let name: String
        let input: [String: String]
        let expected: Expected
    }
    struct Expected: Decodable {
        let cost: String
        let raw_price: String
        let price: String
        let effective_hourly: String?
    }

    func loadCases() throws -> [Case] {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "pricing-cases", withExtension: "json"), "pricing-cases.json missing from test bundle")
        return try JSONDecoder().decode(CaseFile.self, from: Data(contentsOf: url)).cases
    }

    private func dec(_ s: String?, file: StaticString = #filePath, line: UInt = #line) -> Decimal {
        guard let s, let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else {
            XCTFail("bad decimal \(s ?? "nil")", file: file, line: line); return 0
        }
        return d
    }

    func testSharedCases() throws {
        let cases = try loadCases()
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let input = PricingEngine.Input(
                ingredientCost: dec(c.input["ingredient_cost"]),
                packagingCost: dec(c.input["packaging_cost"]),
                overheadPerOrder: dec(c.input["overhead_per_order"]),
                laborHours: dec(c.input["labor_hours"]),
                hourlyRate: dec(c.input["hourly_rate"]),
                marginPct: dec(c.input["margin_pct"]),
                roundingStep: dec(c.input["rounding_step"])
            )
            let out = PricingEngine.price(input)
            XCTAssertEqual(out.cost, dec(c.expected.cost), "cost — \(c.name)")
            XCTAssertEqual(out.rawPrice, dec(c.expected.raw_price), "raw price — \(c.name)")
            XCTAssertEqual(out.price, dec(c.expected.price), "price — \(c.name)")
            if let expectedWage = c.expected.effective_hourly {
                let wage = try XCTUnwrap(out.effectiveHourly, "wage — \(c.name)")
                XCTAssertEqual(PricingEngine.round(wage, scale: 2), dec(expectedWage), "wage — \(c.name)")
            } else {
                XCTAssertNil(out.effectiveHourly, "wage should be nil — \(c.name)")
            }
        }
    }

    func testPanScale() {
        XCTAssertEqual(PricingEngine.panScale(diameterInches: 8), 1)
        XCTAssertEqual(PricingEngine.panScale(diameterInches: 10), Decimal(string: "1.5625"))
        XCTAssertEqual(PricingEngine.panScale(diameterInches: 6), Decimal(string: "0.5625"))
    }

    func testDeposit() {
        XCTAssertEqual(DepositCalculator.deposit(total: 130, pct: Decimal(string: "0.5")!), 65)
        XCTAssertEqual(DepositCalculator.deposit(total: 45, pct: Decimal(string: "0.5")!), 23) // 22.5 → 23
        XCTAssertEqual(DepositCalculator.deposit(total: 0, pct: Decimal(string: "0.5")!), 0)
    }

    func testUnits() {
        XCTAssertEqual(Units.convert(1, from: "kg", to: "g"), 1000)
        XCTAssertEqual(Units.convert(2, from: "dozen", to: "each"), 24)
        XCTAssertNil(Units.convert(1, from: "cup", to: "g"))
    }
}

final class CapacityPlannerTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        c.firstWeekday = 2
        return c
    }()

    func day(_ d: Int, hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
    }

    func testDayFullAndWarnings() {
        let planner = CapacityPlanner(
            limits: .init(perDayOrders: 3, perWeekOrders: 10),
            bookings: [.init(date: day(12, hour: 14), units: 1), .init(date: day(12, hour: 15), units: 1)],
            blockedDays: [day(25)],
            calendar: cal
        )
        XCTAssertEqual(planner.dayLoad(day(12)).spotsLeft, 1)
        XCTAssertEqual(planner.state(of: day(12)), .hasOrders)
        XCTAssertEqual(planner.state(of: day(25)), .blocked)
        XCTAssertEqual(planner.state(of: day(13)), .empty)
        XCTAssertTrue(planner.warnings(adding: 1, on: day(12)).isEmpty)

        let full = CapacityPlanner(limits: planner.limits, bookings: planner.bookings + [.init(date: day(12, hour: 17), units: 1)], blockedDays: [], calendar: cal)
        XCTAssertEqual(full.state(of: day(12)), .full)
        XCTAssertEqual(full.warnings(adding: 1, on: day(12)), [.dayFull(limit: 3)])
    }
}
