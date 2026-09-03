//
//  HabitCardsView.swift
//  MyLife
//

import SwiftUI

struct HabitCardsView: View {
    let viewModel: HabitsViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.md) {
                ForEach(viewModel.habits) { habit in
                    HabitCard(habit: habit, viewModel: viewModel)
                }
            }
            .padding()
        }
    }
}

#Preview {
    HabitCardsView(viewModel: HabitsViewModel())
}
