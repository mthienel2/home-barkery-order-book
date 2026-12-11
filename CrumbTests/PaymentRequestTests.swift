import XCTest
@testable import Crumb

final class PaymentRequestTests: XCTestCase {
    private func request(amount: Decimal, handles: [String: String]) -> PaymentRequest {
        PaymentRequest(kind: .deposit, amount: amount, customerFirstName: "Maya", orderTitle: "8″ two-layer vanilla",
                       pickup: Date(timeIntervalSince1970: 1_797_000_000), bakeryName: "Sweets by Sam", handles: handles)
    }

    func testVenmoLinkHasRecipientAmountAndNote() throws {
        let r = request(amount: 65, handles: ["Venmo": "@sweets-by-sam"])
        let url = try XCTUnwrap(r.venmoURL)
        let c = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(c.host, "venmo.com")
        XCTAssertEqual(c.path, "/sweets-by-sam")
        XCTAssertEqual(c.queryItems?.first { $0.name == "txn" }?.value, "pay")
        XCTAssertEqual(c.queryItems?.first { $0.name == "amount" }?.value, "65")
        XCTAssertTrue(url.absoluteString.contains("&note=Sweets+by+Sam+deposit+for+"), url.absoluteString)
        XCTAssertTrue(r.venmoNote.hasPrefix("Sweets by Sam deposit for "))
    }

    func testCashAppLinkAndCents() {
        let r = request(amount: Decimal(string: "32.5")!, handles: ["Cash App": "$SweetsBySam"])
        XCTAssertEqual(r.cashAppURL?.absoluteString, "https://cash.app/$SweetsBySam/32.50")
        XCTAssertEqual(r.amountString, "32.50")
    }

    func testMessageListsEveryMethodAndSkipsMissingOnes() {
        let r = request(amount: 65, handles: ["Venmo": "sweets-by-sam", "Zelle": "555-0101", "Cash App": "  "])
        XCTAssertTrue(r.message.contains("Hi Maya!"))
        XCTAssertTrue(r.message.contains("$65.00"))
        XCTAssertTrue(r.message.contains("venmo.com/sweets-by-sam"))
        XCTAssertTrue(r.message.contains("Zelle: 555-0101"))
        XCTAssertFalse(r.message.contains("Cash App"))
        XCTAssertNil(request(amount: 65, handles: [:]).venmoURL)
        XCTAssertFalse(request(amount: 65, handles: [:]).hasAnyMethod)
    }

    func testHandlesWithOrWithoutSymbolsOrLinks() {
        for raw in ["sweetsbysam", "@sweetsbysam", " @sweetsbysam ", "https://venmo.com/u/sweetsbysam", "venmo.com/sweetsbysam?txn=pay"] {
            XCTAssertEqual(PaymentHandle.bare(raw, for: .venmo), "sweetsbysam", raw)
        }
        for raw in ["sweetsbysam", "$sweetsbysam", "https://cash.app/$sweetsbysam", "cash.app/$sweetsbysam/20"] {
            XCTAssertEqual(PaymentHandle.bare(raw, for: .cashApp), "sweetsbysam", raw)
        }
        XCTAssertEqual(PaymentHandle.display("sweetsbysam", for: .venmo), "@sweetsbysam")
        XCTAssertEqual(PaymentHandle.display("sweetsbysam", for: .cashApp), "$sweetsbysam")
        XCTAssertEqual(PaymentHandle.bare("sam@example.com", for: .zelle), "sam@example.com")
        XCTAssertNil(PaymentHandle.bare("  @ ", for: .venmo))
    }
}
