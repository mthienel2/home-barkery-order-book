import SwiftUI
import SwiftData

@main
struct CrumbApp: App {
    let container: ModelContainer
    @State private var sync = SyncService()

    init() {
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
                .task { await sync.start(container: container) }
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SyncService.self) private var sync
    @Query private var customers: [Customer]
    @State private var tab: AppTab = .today
    @State private var showNewOrder = false
    @AppStorage("hasSeenPaywall") private var hasSeenPaywall = false

    var body: some View {
        TabView(selection: $tab) {
            TodayView(onNewOrder: { showNewOrder = true }, onOpenCalendar: { tab = .calendar })
                .tag(AppTab.today)
                .toolbar(.hidden, for: .tabBar)
            CalendarScreen(onNewOrder: { showNewOrder = true })
                .tag(AppTab.calendar)
                .toolbar(.hidden, for: .tabBar)
            OrdersScreen(onNewOrder: { showNewOrder = true })
                .tag(AppTab.orders)
                .toolbar(.hidden, for: .tabBar)
            PricingScreen()
                .tag(AppTab.pricing)
                .toolbar(.hidden, for: .tabBar)
            MoreScreen()
                .tag(AppTab.more)
                .toolbar(.hidden, for: .tabBar)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CrumbTabBar(selection: $tab)
        }
        .tint(Sprinkles.accent)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                sync.scheduleSync(after: 0)
                BirthdayReminders.reschedule(customers: customers)
            }
        }
        .sheet(isPresented: $showNewOrder) {
            NewOrderView()
        }
        // TODO(week 4): onboarding questions + RevenueCat entitlement check before this.
        .fullScreenCover(isPresented: Binding(get: { !hasSeenPaywall }, set: { if !$0 { hasSeenPaywall = true } })) {
            PaywallView(onContinue: { hasSeenPaywall = true })
        }
    }
}
