import Foundation

/// Bakers type handles however they like: "@sweetsbysam", "sweetsbysam", "$sweetsbysam",
/// or a pasted link like "https://venmo.com/u/sweetsbysam". This turns any of those into the
/// bare username for links, and the familiar "@name" / "$name" form for printing.
enum PaymentHandle {
    /// The bare username or tag, or nil if there's nothing usable.
    static func bare(_ raw: String?, for method: PaymentMethod) -> String? {
        guard var v = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
        switch method {
        case .venmo:
            v = stripLink(v, hosts: ["account.venmo.com/u/", "venmo.com/u/", "venmo.com/code?user_id=", "venmo.com/"])
            while v.first == "@" { v.removeFirst() }
        case .cashApp:
            v = stripLink(v, hosts: ["cash.app/", "cash.me/"])
            while v.first == "$" { v.removeFirst() }
        default:
            return v   // Zelle: an email or phone number, used as typed.
        }
        // Usernames have no spaces, slashes or query strings.
        v = String(v.prefix { !"/?# ".contains($0) })
        return v.isEmpty ? nil : v
    }

    /// How a handle is shown to customers: "@name" for Venmo, "$name" for Cash App.
    static func display(_ raw: String?, for method: PaymentMethod) -> String? {
        guard let b = bare(raw, for: method) else { return nil }
        switch method {
        case .venmo: return "@" + b
        case .cashApp: return "$" + b
        default: return b
        }
    }

    private static func stripLink(_ s: String, hosts: [String]) -> String {
        var v = s
        for prefix in ["https://", "http://", "www."] where v.lowercased().hasPrefix(prefix) {
            v.removeFirst(prefix.count)
        }
        for host in hosts where v.lowercased().hasPrefix(host) {
            v.removeFirst(host.count)
            break
        }
        return v
    }
}
