import SwiftUI

/// The time / name / product / pill row used on Today, Orders and Calendar.
struct OrderRow: View {
    let order: Order
    var showsDate = false

    var body: some View {
        HStack(spacing: 14) {
            leading
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(order.customer?.shortName ?? "No customer")
                    .font(.crumbBodyBold)
                    .lineLimit(1)
                Text(order.title.isEmpty ? "Untitled order" : order.title)
                    .font(.crumbLabel)
                    .foregroundStyle(Sprinkles.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            let badge = order.badge()
            Pill(text: badge.text, style: badge.style)
        }
        .foregroundStyle(Sprinkles.ink)
        .crumbCard(vertical: 14, horizontal: 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var leading: some View {
        if order.status == .inquiry && !showsDate {
            VStack(alignment: .leading, spacing: 0) {
                Text("New").font(.nunito(16, .black))
                Text(order.source == "shop" ? "Shop" : "DM").font(.nunito(11)).foregroundStyle(Sprinkles.muted)
            }
        } else if showsDate {
            VStack(alignment: .leading, spacing: 0) {
                Text(order.pickupAt.formatted(.dateTime.month(.abbreviated).day())).font(.nunito(15, .black))
                Text(order.pickupAt.formatted(.dateTime.hour().minute())).font(.nunito(11)).foregroundStyle(Sprinkles.muted)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(order.pickupAt.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))
                    .font(.nunito(16, .black))
                Text(order.pickupAt.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))).filter { $0.isLetter })
                    .font(.nunito(11))
                    .foregroundStyle(Sprinkles.muted)
            }
        }
    }
}

extension Order {
    /// Status pill copy and color, following the mockups.
    func badge(now: Date = .now, calendar: Calendar = .current) -> (text: String, style: PillStyle) {
        switch status {
        case .inquiry: return ("Inquiry", .pink)
        case .quoted: return ("Quoted", .pink)
        case .cancelled: return ("Cancelled", .neutral)
        default: break
        }
        if isPaidInFull { return ("Paid in full", .paid) }
        let soon = calendar.isDate(pickupAt, inSameDayAs: now) || pickupAt < now
        if isDepositPaid {
            return soon ? ("\(Money.format(balanceDue)) due", .due) : ("Deposit paid", .paid)
        }
        if depositDue > 0 { return ("Deposit due", .due) }
        return (status.title, .pink)
    }
}
