import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// CSV export of orders and customers (spec: "Data safety"). Also what a lapsed subscriber can still do.
enum CSVExporter {
    static func escape(_ value: String) -> String {
        if value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    static func row(_ fields: [String]) -> String { fields.map(escape).joined(separator: ",") }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    @MainActor
    static func orders(_ orders: [Order]) -> String {
        var lines = [row(["id", "customer", "phone", "status", "title", "pickup_at", "fulfillment", "address", "flavors", "fillings", "design_notes", "allergens", "price_total", "delivery_fee", "deposit_due", "deposit_paid_at", "balance_due", "balance_paid_at", "payment_method", "internal_notes"])]
        for o in orders {
            lines.append(row([
                o.id.uuidString, o.customer?.name ?? "", o.customer?.phone ?? "", o.status.rawValue, o.title,
                iso.string(from: o.pickupAt), o.fulfillment.rawValue, o.address, o.flavors, o.fillings, o.designNotes,
                o.allergens.joined(separator: "; "), "\(o.priceTotal)", "\(o.deliveryFee)", "\(o.depositDue)",
                o.depositPaidAt.map(iso.string(from:)) ?? "", "\(o.balanceDue)", o.balancePaidAt.map(iso.string(from:)) ?? "",
                o.paymentMethod?.title ?? "", o.internalNotes,
            ]))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    @MainActor
    static func customers(_ customers: [Customer]) -> String {
        var lines = [row(["id", "name", "phone", "email", "allergies", "birthday", "orders", "total_spent", "notes"])]
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        day.locale = Locale(identifier: "en_US_POSIX")
        for c in customers {
            lines.append(row([
                c.id.uuidString, c.name, c.phone, c.email, c.allergies, c.birthday.map(day.string(from:)) ?? "",
                "\(c.orders.count)", "\(c.totalSpent)", c.notes,
            ]))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

struct CSVFile: Transferable {
    let name: String
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.name)
            try Data(file.text.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
