//
//  RootTabView.swift
//  MyLife
//

import SwiftUI
import SwiftData

struct RootTabView: View {
    let eventRepository: EventRepository
    let habitRepository: HabitRepository
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue
    @State private var tabSelection = TabSelectionStore()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MobilityStore.self) private var mobility
    private let tracker = LocationTracker.shared

    var body: some View {
        @Bindable var tabSelection = tabSelection

        TabView(selection: $tabSelection.selection) {
            TodayView(repository: eventRepository, habitRepository: habitRepository)
                .tabItem { Label("Today", systemImage: "sun.horizon.fill") }
                .tag(AppTab.today)

            TimelineView(repository: eventRepository)
                .tabItem { Label("Timeline", systemImage: "clock.fill") }
                .tag(AppTab.timeline)

            MoneyView()
                .tabItem { Label("Money", systemImage: "dollarsign.circle.fill") }
                .tag(AppTab.money)

            HealthView()
                .tabItem { Label("Health", systemImage: "heart.fill") }
                .tag(AppTab.health)

            HabitsView(repository: habitRepository)
                .tabItem { Label("Habits", systemImage: "checkmark.circle.fill") }
                .tag(AppTab.habits)
        }
        .environment(tabSelection)
        .onChange(of: MoneyAlerts.shared.opensMoney, initial: true) { _, opens in
            guard opens else { return }
            tabSelection.selection = .money
            MoneyAlerts.shared.opensMoney = false
        }
        // Visits, drives or places changed.
        .onChange(of: tracker.revision, initial: true) { _, _ in mobility.reload() }
        .overlay { if AppLock.shared.isLocked { LockedView() } }
        .onChange(of: scenePhase, initial: true) { _, phase in AppLock.shared.sceneChanged(phase) }
        // Automatic habits catch up whenever the app comes to the foreground.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                WidgetSync.shared.applyPendingTaps()
                Task { await tracker.registerPlaces() }
                Task {
                    await PendingReports.shared.flush(eventRepository: eventRepository)
                    await AutoHabitEngine.shared.sync()
                    WidgetSync.shared.refresh()
                }
            } else if phase == .background {
                WidgetSync.shared.refresh()
            }
        }
        .preferredColorScheme(AppearanceMode(rawValue: appearanceModeRaw)?.colorScheme)
    }
}

#Preview {
    let container = try! ModelContainer(for: PersistedEvent.self, PersistedHabit.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    RootTabView(eventRepository: EventRepository(modelContext: container.mainContext), habitRepository: HabitRepository(modelContext: container.mainContext))
        .environment(AuthService.shared)
        .environment(HealthStore.shared)
        .environment(LocationTracker.shared)
        .environment(MoneyStore(eventRepository: nil))
        .environment(MobilityStore(context: container.mainContext))
}
