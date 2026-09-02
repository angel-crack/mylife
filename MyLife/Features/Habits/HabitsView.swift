//
//  HabitsView.swift
//  MyLife
//

import SwiftUI

struct HabitsView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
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
