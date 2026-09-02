//
//  HabitsView.swift
//  MyLife
//

import SwiftUI

struct HabitsView: View {
    var body: some View {
        NavigationStack {
            EmptyStateView(
                symbolName: "checkmark.circle.fill",
                title: "Habits",
                message: "Habit and goal tracking are coming soon."
            )
            .navigationTitle("Habits")
        }
    }
}

#Preview {
    HabitsView()
}
