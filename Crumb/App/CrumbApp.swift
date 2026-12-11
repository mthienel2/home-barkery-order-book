import SwiftUI
import SwiftData

@main
struct CrumbApp: App {
    let container: ModelContainer
    @State private var sync = SyncService()
    @State private var subscriptions = SubscriptionStore()

    init() {
        Telemetry.start()
        KeyboardAssist.shared.start()
        do {
            container = try ModelContainer(for: Schema(CrumbSchema.models))
        } catch {
            fatalError("Could not open the local store: \(error)")
        }
        let context = container.mainContext
        Seed.ensureDefaults(in: context)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-seedSampleData") {
            Seed.sampleOrders(in: context)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(sync)
                .environment(subscriptions)
                .task { await subscriptions.start() }
                .task { await sync.start(container: container) }
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    enum Cover: String, Identifiable { case onboarding, paywall; var id: String { rawValue } }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(SyncService.self) private var sync
    @Environment(SubscriptionStore.self) private var subscriptions
    @Query private var customers: [Customer]
    @State private var tab: AppTab = .today
    @State private var showNewOrder = false
    @State private var showRenew = false
    /// Kept under its original key so earlier test installs count as onboarded.
    @AppStorage("hasSeenPaywall") private var hasOnboarded = false

    /// Onboarding first; after that, the hard paywall whenever there's no subscription at all.
    private var cover: Binding<Cover?> {
        Binding(
            get: {
                if !hasOnboarded { return .onboarding }
                return subscriptions.needsPaywall ? .paywall : nil
            },
            set: { _ in }
        )
    }

    var body: some View {
        TabView(selection: $tab) {
            TodayView(onNewOrder: newOrder, onOpenCalendar: { tab = .calendar })
                .tag(AppTab.today)
                .toolbar(.hidden, for: .tabBar)
            CalendarScreen(onNewOrder: newOrder)
                .tag(AppTab.calendar)
                .toolbar(.hidden, for: .tabBar)
            OrdersScreen(onNewOrder: newOrder)
                .tag(AppTab.orders)
                .toolbar(.hidden, for: .tabBar)
            PricingScreen()
                .tag(AppTab.pricing)
                .toolbar(.hidden, for: .tabBar)
            MoreScreen()
                .tag(AppTab.more)
                .toolbar(.hidden, for: .tabBar)
        }
        // Every scroll view in the tabs (pushed screens included) adds this much bottom room,
        // via crumbScreen() / clearsTabBar(), so its last row can scroll above the tab bar.
        .environment(\.tabBarClearance, CrumbTabBar.height)
        .safeAreaInset(edge: .top, spacing: 0) {
            if subscriptions.isReadOnly {
                ReadOnlyBanner { showRenew = true }
            }
        }
        // Drawn over the tabs; each tab reserves room for it with reservesCrumbTabBar().
        // (A safeAreaInset on the TabView doesn't reach the scroll views inside each tab,
        // so the end of long screens like Order details was stuck behind the bar.)
        .overlay(alignment: .bottom) {
            CrumbTabBar(selection: $tab)
        }
        .environment(\.isReadOnly, subscriptions.isReadOnly)
        .tint(Sprinkles.accent)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                sync.scheduleSync(after: 0)
                BirthdayReminders.reschedule(customers: customers)
                Task { await subscriptions.refreshStatus() }
            }
        }
        .sheet(isPresented: $showNewOrder) {
            NewOrderView()
        }
        .sheet(isPresented: $showRenew) {
            PaywallView(canClose: true, onDone: {})
        }
        .fullScreenCover(item: cover) { which in
            switch which {
            case .onboarding:
                OnboardingView(onFinish: { hasOnboarded = true })
            case .paywall:
                PaywallView(canClose: false, onDone: {})
            }
        }
    }

    private func newOrder() {
        if subscriptions.isReadOnly { showRenew = true } else { showNewOrder = true }
    }
}

/// Lapsed subscribers keep full read access and export (spec: nobody's orders are held hostage).
struct ReadOnlyBanner: View {
    var onRenew: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill").font(.system(size: 13, weight: .bold))
            Text("Your subscription ended. Your orders are read-only, and you can still export them.")
                .font(.crumbLabel)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Renew", action: onRenew)
                .font(.crumbLabelBold)
                .foregroundStyle(Sprinkles.link)
                .frame(minHeight: Sprinkles.minTouch)
        }
        .foregroundStyle(Sprinkles.dueFG)
        .padding(.horizontal, 16)
        .background(Sprinkles.dueBG)
    }
}
