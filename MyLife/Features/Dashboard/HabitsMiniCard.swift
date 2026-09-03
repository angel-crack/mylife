//
//  HabitsMiniCard.swift
//  MyLife
//
//  Compact replacement for the "Habits" metric tile: shows incomplete
//  habits as tap-to-progress icon squares, scrolling horizontally if more
//  than fit in the tile.
//

import SwiftUI

struct HabitsMiniCard: View {
    let habits: [Habit]
    let progressText: String
    let onTap: (Habit) -> Void

    var body: some View {
        AppCard {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.teal)

            HStack {
                Text("Habits")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
                Spacer()
                Text(progressText)
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
            }

            if habits.isEmpty {
                Text("All done")
                    .font(AppTypography.title)
                    .foregroundStyle(AppColors.primaryText)
            } else if habits.count > 3 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppSpacing.sm) {
                        ForEach(habits) { habit in
                            iconButton(for: habit)
                        }
                    }
                }
            } else {
                HStack(spacing: AppSpacing.sm) {
                    ForEach(habits) { habit in
                        iconButton(for: habit)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func iconButton(for habit: Habit) -> some View {
        Button {
            onTap(habit)
        } label: {
            HabitIconView(icon: habit.icon)
                .font(.title3)
                .foregroundStyle(habit.colorToken.color)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(habit.colorToken.color.opacity(0.15), in: RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    HabitsMiniCard(habits: Array(HabitsViewModel().habits.prefix(3)), progressText: "5/8") { _ in }
        .padding()
}
