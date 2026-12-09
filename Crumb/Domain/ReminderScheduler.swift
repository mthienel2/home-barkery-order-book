import Foundation
import UserNotifications

/// Local notifications (spec: balance due, pickup tomorrow, deposit overdue).
/// Identifiers are derived from the order id so rescheduling replaces old ones.
enum ReminderScheduler {
    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    @MainActor
    static func reschedule(for order: Order, bakery: Bakery?, now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        let base = order.id.uuidString
        let ids = ["balance", "pickup", "deposit"].map { "\(base).\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)

        guard order.status.isOpen, order.status != .inquiry else { return }
        let cal = Calendar.current
        let who = order.customer?.shortName ?? "A customer"

        func schedule(_ id: String, at date: Date, title: String, body: String) {
            guard date > now else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.userInfo = ["orderID": base]
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            center.add(UNNotificationRequest(identifier: "\(base).\(id)", content: content, trigger: trigger))
        }

        // Balance due: N days before pickup, 9 AM.
        if !order.isPaidInFull, order.isDepositPaid, order.balanceDue > 0 {
            let days = bakery?.balanceReminderDays ?? 3
            if let day = cal.date(byAdding: .day, value: -days, to: order.pickupAt),
               let at = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day) {
                schedule("balance", at: at, title: "Balance due", body: "\(who) owes \(Money.format(order.balanceDue)) for \(order.title).")
            }
        }

        // Pickup tomorrow: the evening before, 6 PM.
        if let day = cal.date(byAdding: .day, value: -1, to: order.pickupAt),
           let at = cal.date(bySettingHour: 18, minute: 0, second: 0, of: day) {
            let time = order.pickupAt.formatted(date: .omitted, time: .shortened)
            schedule("pickup", at: at, title: "Pickup tomorrow", body: "\(who) · \(order.title) at \(time).")
        }

        // Deposit overdue: 2 days after the quote was saved, if still unpaid.
        if order.status == .quoted, order.depositDue > 0, !order.isDepositPaid,
           let at = cal.date(byAdding: .day, value: 2, to: order.createdAt) {
            schedule("deposit", at: at, title: "Deposit not in yet", body: "\(who) hasn’t paid the \(Money.format(order.depositDue)) deposit.")
        }
    }
}
