//
//  RootTabView.swift
//  MyLife
//

import SwiftUI

struct RootTabView: View {
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue
    @State private var tabSelection = TabSelectionStore()

    var body: some View {
        @Bindable var tabSelection = tabSelection

        TabView(selection: $tabSelection.selection) {
            DashboardView()
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.dashboard)

            TimelineView()
                .tabItem { Label("Timeline", systemImage: "clock.fill") }
                .tag(AppTab.timeline)

            MoneyView()
                .tabItem { Label("Money", systemImage: "dollarsign.circle.fill") }
                .tag(AppTab.money)

            HealthView()
                .tabItem { Label("Health", systemImage: "heart.fill") }
                .tag(AppTab.health)

            HabitsView()
                .tabItem { Label("Habits", systemImage: "checkmark.circle.fill") }
                .tag(AppTab.habits)
        }
        .environment(tabSelection)
        .preferredColorScheme(AppearanceMode(rawValue: appearanceModeRaw)?.colorScheme)
    }
}

#Preview {
    RootTabView()
}
