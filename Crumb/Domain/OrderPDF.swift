import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// A plain-value snapshot of an order, so the PDF can be rendered off the main actor
/// without touching SwiftData models.
struct OrderDocument: Sendable {
    struct Line: Sendable { let label: String; let value: String }

    /// Quote before the order is confirmed, invoice while money is owed, receipt once it's paid.
    enum Kind: String, Sendable {
        case quote = "Quote", invoice = "Invoice", receipt = "Receipt"

        @MainActor static func of(_ order: Order) -> Kind {
            if order.isPaidInFull && order.total > 0 { return .receipt }
            if (order.status == .inquiry || order.status == .quoted) && !order.isDepositPaid { return .quote }
            return .invoice
        }
    }

    let kind: Kind
    let bakeryName: String
    let bakeryCity: String
    let logo: Data?
    let paymentHandles: [String: String]
    let customerName: String
    let title: String
    let number: String
    let details: [Line]
    let money: [Line]
    let allergens: String
    let footer: String

    var fileName: String {
        let who = customerName.replacingOccurrences(of: " ", with: "-")
        return "\(kind.rawValue)-\(who)-\(number).pdf"
    }
}

/// Transferable wrapper used with ShareLink (Messages, Instagram DM, email…).
struct OrderPDF: Transferable {
    let document: OrderDocument

    @MainActor
    init(order: Order, bakery: Bakery) {
        let kind = OrderDocument.Kind.of(order)
        var details: [OrderDocument.Line] = [
            .init(label: order.fulfillment == .delivery ? "Delivery" : "Pickup",
                  value: order.pickupAt.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute())),
        ]
        if !order.title.isEmpty { details.append(.init(label: "Order", value: order.title)) }
        if let s = order.servings { details.append(.init(label: "Serves", value: "\(s)")) }
        if !order.flavors.isEmpty { details.append(.init(label: "Flavor", value: order.flavors)) }
        if !order.fillings.isEmpty { details.append(.init(label: "Filling", value: order.fillings)) }
        if !order.designNotes.isEmpty { details.append(.init(label: "Design", value: order.designNotes)) }
        if order.fulfillment == .delivery, !order.address.isEmpty { details.append(.init(label: "Address", value: order.address)) }

        var money: [OrderDocument.Line] = [.init(label: "Price", value: Money.format(order.priceTotal, cents: true))]
        if order.fulfillment == .delivery, order.deliveryFee > 0 {
            money.append(.init(label: "Delivery", value: Money.format(order.deliveryFee, cents: true)))
        }
        money.append(.init(label: "Total", value: Money.format(order.total, cents: true)))
        if kind == .receipt {
            // Each payment with its date and method, then a zero balance.
            for p in order.payments.sorted(by: { $0.createdAt < $1.createdAt }) {
                let what = p.kind == .deposit ? "Deposit" : p.kind == .refund ? "Refund" : "Payment"
                let when = p.createdAt.formatted(.dateTime.month(.abbreviated).day())
                let amount = p.kind == .refund ? "−" + Money.format(p.amount, cents: true) : Money.format(p.amount, cents: true)
                money.append(.init(label: "\(what) · \(p.method.title) · \(when)", value: amount))
            }
            money.append(.init(label: "Balance", value: Money.format(0, cents: true)))
        } else {
            if order.depositDue > 0 {
                money.append(.init(label: order.isDepositPaid ? "Deposit paid" : "Deposit to confirm",
                                   value: Money.format(order.depositDue, cents: true)))
            }
            money.append(.init(label: "Balance due", value: Money.format(order.balanceDue, cents: true)))
        }

        document = OrderDocument(
            kind: kind,
            bakeryName: bakery.name.isEmpty ? "My Bakery" : bakery.name,
            bakeryCity: bakery.city,
            logo: bakery.logoData,
            paymentHandles: kind == .receipt ? [:] : bakery.paymentHandles,   // nothing left to pay
            customerName: order.customer?.name ?? "Customer",
            title: order.title,
            number: String(order.id.uuidString.prefix(6)).uppercased(),
            details: details,
            money: money,
            allergens: order.allergens.isEmpty ? "" : "Contains: " + order.allergens.joined(separator: ", "),
            footer: {
                switch kind {
                case .quote: "This quote holds for 7 days. Your date is reserved once the deposit is received."
                case .invoice: "Thank you for your order! Please pay the balance by pickup."
                case .receipt: "Paid in full. Thank you for your order!"
                }
            }()
        )
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { pdf in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(pdf.document.fileName)
            try OrderPDFRenderer.render(pdf.document).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

enum OrderPDFRenderer {
    static let page = CGRect(x: 0, y: 0, width: 612, height: 792) // US Letter

    static func render(_ doc: OrderDocument) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let ink = UIColor(red: 0x3A/255, green: 0x23/255, blue: 0x40/255, alpha: 1)
        let muted = UIColor(red: 0x6E/255, green: 0x56/255, blue: 0x75/255, alpha: 1)
        let accent = UIColor(red: 0xD6/255, green: 0x33/255, blue: 0x6C/255, alpha: 1)
        let pink = UIColor(red: 0xFF/255, green: 0xD6/255, blue: 0xE4/255, alpha: 1)
        let paidFG = UIColor(red: 0x1E/255, green: 0x6B/255, blue: 0x4A/255, alpha: 1)
        let paidBG = UIColor(red: 0xD3/255, green: 0xF5/255, blue: 0xE6/255, alpha: 1)

        func font(_ name: String, _ size: CGFloat) -> UIFont { UIFont(name: name, size: size) ?? .systemFont(ofSize: size) }
        func draw(_ text: String, at point: CGPoint, font: UIFont, color: UIColor, width: CGFloat = 512, align: NSTextAlignment = .left) -> CGFloat {
            let style = NSMutableParagraphStyle(); style.alignment = align
            let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            let rect = attr.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], context: nil)
            attr.draw(with: CGRect(origin: point, size: CGSize(width: width, height: ceil(rect.height))), options: [.usesLineFragmentOrigin], context: nil)
            return ceil(rect.height)
        }

        return renderer.pdfData { ctx in
            ctx.beginPage()
            var y: CGFloat = 50
            let left: CGFloat = 50

            if let data = doc.logo, let logo = UIImage(data: data) {
                logo.draw(in: CGRect(x: left, y: y, width: 56, height: 56))
            }
            let textLeft = doc.logo == nil ? left : left + 70
            _ = draw(doc.bakeryName, at: CGPoint(x: textLeft, y: y), font: font("Nunito-Black", 22), color: ink, width: 300)
            if !doc.bakeryCity.isEmpty {
                _ = draw(doc.bakeryCity, at: CGPoint(x: textLeft, y: y + 30), font: font("Nunito-Regular", 12), color: muted, width: 300)
            }
            _ = draw(doc.kind.rawValue.uppercased(), at: CGPoint(x: 350, y: y), font: font("Nunito-Black", 22), color: accent, width: 212, align: .right)
            _ = draw("#\(doc.number) · \(Date.now.formatted(date: .abbreviated, time: .omitted))", at: CGPoint(x: 350, y: y + 30), font: font("Nunito-Regular", 12), color: muted, width: 212, align: .right)
            y += 90

            _ = draw("For", at: CGPoint(x: left, y: y), font: font("Nunito-Bold", 11), color: muted)
            y += 16
            y += draw(doc.customerName, at: CGPoint(x: left, y: y), font: font("Nunito-Black", 18), color: ink) + 16

            for line in doc.details {
                _ = draw(line.label, at: CGPoint(x: left, y: y), font: font("Nunito-Regular", 12), color: muted, width: 140)
                y += max(18, draw(line.value, at: CGPoint(x: left + 150, y: y), font: font("Nunito-Bold", 12), color: ink, width: 362)) + 6
            }

            if !doc.allergens.isEmpty {
                y += 8
                let box = CGRect(x: left, y: y, width: 512, height: 30)
                pink.setFill(); UIBezierPath(roundedRect: box, cornerRadius: 10).fill()
                _ = draw(doc.allergens, at: CGPoint(x: left + 12, y: y + 7), font: font("Nunito-ExtraBold", 12), color: ink, width: 488)
                y += 42
            }

            y += 12
            UIColor(red: 0xF6/255, green: 0xDC/255, blue: 0xE6/255, alpha: 1).setFill()
            UIRectFill(CGRect(x: left, y: y, width: 512, height: 1))
            y += 14
            for line in doc.money {
                let bold = line.label == "Total"
                _ = draw(line.label, at: CGPoint(x: left, y: y), font: font(bold ? "Nunito-Black" : "Nunito-Regular", bold ? 14 : 12), color: bold ? ink : muted, width: 300)
                _ = draw(line.value, at: CGPoint(x: 350, y: y), font: font(bold ? "Nunito-Black" : "Nunito-Bold", bold ? 14 : 12), color: ink, width: 212, align: .right)
                y += 22
            }

            if doc.kind == .receipt {
                // "PAID IN FULL" stamp under the totals.
                y += 6
                let stamp = "PAID IN FULL"
                let f = font("Nunito-Black", 13)
                let w = (stamp as NSString).size(withAttributes: [.font: f]).width + 28
                let box = CGRect(x: left + 512 - w, y: y, width: w, height: 28)
                paidBG.setFill(); UIBezierPath(roundedRect: box, cornerRadius: 14).fill()
                _ = draw(stamp, at: CGPoint(x: box.minX, y: y + 6), font: f, color: paidFG, width: w, align: .center)
                y += 36
            }

            if !doc.paymentHandles.isEmpty {
                y += 16
                _ = draw("Pay with", at: CGPoint(x: left, y: y), font: font("Nunito-Bold", 11), color: muted)
                y += 16
                for (app, handle) in doc.paymentHandles.sorted(by: { $0.key < $1.key }) {
                    let method = PaymentMethod.allCases.first { $0.title == app }
                    guard let shown = method.flatMap({ PaymentHandle.display(handle, for: $0) }) ?? (handle.isEmpty ? nil : handle) else { continue }
                    y += draw("\(app): \(shown)", at: CGPoint(x: left, y: y), font: font("Nunito-Bold", 12), color: ink) + 4
                }
            }

            _ = draw(doc.footer, at: CGPoint(x: left, y: page.height - 70), font: font("Nunito-Regular", 11), color: muted)
        }
    }
}
