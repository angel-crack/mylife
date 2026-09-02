//
//  HabitCard.swift
//  MyLife
//

import SwiftUI

struct HabitCard: View {
    let habit: Habit
    let onToggle: () -> Void

    var body: some View {
        AppCard {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: habit.symbolName)
                    .font(.headline)
                    .foregroundStyle(habit.colorToken.color)
                    .frame(width: 36, height: 36)
                    .background(habit.colorToken.color.opacity(0.15), in: RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))

                Text(habit.name)
                    .font(AppTypography.headline)
                    .foregroundStyle(AppColors.primaryText)

                Spacer()

                Button(action: onToggle) {
                    Image(systemName: habit.isCompletedToday ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(habit.isCompletedToday ? habit.colorToken.color : AppColors.secondaryText)
                }
                .buttonStyle(.plain)
            }

            HabitHistoryStrip(history: habit.recentCompletions, tint: habit.colorToken.color)
        }
    }
}

#Preview {
    HabitCard(
        habit: Habit(name: "Drink water", symbolName: "drop.fill", colorToken: .blue, recentCompletions: [true, false, true, true, false, true, true]),
        onToggle: {}
    )
    .padding()
}
