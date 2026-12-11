import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case today, calendar, orders, pricing, more
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .calendar: "Calendar"
        case .orders: "Orders"
        case .pricing: "Pricing"
        case .more: "More"
        }
    }

    /// SF Symbols; the tab bar shows the filled variant for the selected tab.
    var systemImage: String {
        switch self {
        case .today: "sun.max"
        case .calendar: "calendar"
        case .orders: "list.clipboard"
        case .pricing: "tag"
        case .more: "ellipsis.circle"
        }
    }

    var label: some View { Label(title, systemImage: systemImage) }
}
