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

    var body: some View {
        @Bindable var tabSelection = tabSelection

        TabView(selection: $tabSelection.selection) {
            DashboardView(repository: eventRepository, habitRepository: habitRepository)
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.dashboard)

            TimelineView(repository: eventRepository)
                .tabItem { Label("Timeline", systemImage: "clock.fill") }
                .tag(AppTab.timeline)

            MoneyView(eventRepository: eventRepository)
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
        .preferredColorScheme(AppearanceMode(rawValue: appearanceModeRaw)?.colorScheme)
    }
}

#Preview {
    let container = try! ModelContainer(for: PersistedEvent.self, PersistedHabit.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    RootTabView(eventRepository: EventRepository(modelContext: container.mainContext), habitRepository: HabitRepository(modelContext: container.mainContext))
        .environment(AuthService.shared)
        .environment(HealthStore.shared)
}
