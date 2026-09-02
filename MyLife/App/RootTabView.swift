//
//  RootTabView.swift
//  MyLife
//

import SwiftUI

struct RootTabView: View {
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue

    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2.fill") }

            TimelineView()
                .tabItem { Label("Timeline", systemImage: "clock.fill") }

            MoneyView()
                .tabItem { Label("Money", systemImage: "dollarsign.circle.fill") }

            HealthView()
                .tabItem { Label("Health", systemImage: "heart.fill") }

            HabitsView()
                .tabItem { Label("Habits", systemImage: "checkmark.circle.fill") }
        }
        .preferredColorScheme(AppearanceMode(rawValue: appearanceModeRaw)?.colorScheme)
    }
}

#Preview {
    RootTabView()
}
