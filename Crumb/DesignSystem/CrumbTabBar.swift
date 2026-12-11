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
}

/// Text-only tab bar with a small accent dot over the active tab (Sprinkles mockups).
struct CrumbTabBar: View {
    /// Height above the home indicator: 8 pt top padding + 48 pt buttons.
    static let height: CGFloat = 56

    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let active = tab == selection
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 4) {
                        Circle()
                            .fill(active ? Sprinkles.accent : .clear)
                            .frame(width: 6, height: 6)
                        Text(tab.title)
                            .font(.nunito(11, active ? .black : .semibold, relativeTo: .caption2))
                            .foregroundStyle(active ? Sprinkles.accent : Sprinkles.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .background(
            Sprinkles.card
                .overlay(alignment: .top) { CrumbDivider() }
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

private struct TabBarClearanceKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Height of CrumbTabBar for screens inside the tabs; 0 elsewhere.
    var tabBarClearance: CGFloat {
        get { self[TabBarClearanceKey.self] }
        set { self[TabBarClearanceKey.self] = newValue }
    }
}

private struct ClearsTabBar: ViewModifier {
    @Environment(\.tabBarClearance) private var clearance
    func body(content: Content) -> some View {
        content.safeAreaPadding(.bottom, clearance)
    }
}

extension View {
    /// Put directly on a ScrollView, List or Form: lets its last row scroll clear of the tab bar.
    /// (Padding the TabView or NavigationStack doesn't reach pushed screens' scroll views.)
    func clearsTabBar() -> some View { modifier(ClearsTabBar()) }
}
