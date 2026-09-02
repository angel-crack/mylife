//
//  HabitsTableView.swift
//  MyLife
//
//  Weekly grid of habits vs. days, similar to a habit-tracker heatmap table.
//

import SwiftUI

struct HabitsTableView: View {
    let viewModel: HabitsViewModel

    private var days: [Date] { viewModel.recentDays }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(title: "\(viewModel.habits.count) Habits")
                    .padding(.horizontal)

                AppCard {
                    Grid(horizontalSpacing: AppSpacing.sm, verticalSpacing: AppSpacing.sm) {
                        GridRow {
                            Text("")
                                .frame(width: 100, alignment: .leading)
                            ForEach(days, id: \.self) { day in
                                VStack(spacing: 2) {
                                    Text(day.weekdayLetter)
                                        .font(.caption2)
                                        .foregroundStyle(AppColors.secondaryText)
                                    Text(day.dayNumberText)
                                        .font(.caption.bold())
                                        .foregroundStyle(AppColors.primaryText)
                                }
                                .frame(width: 26)
                            }
                        }

                        Divider()
                            .gridCellColumns(days.count + 1)

                        ForEach(viewModel.habits) { habit in
                            GridRow {
                                HStack(spacing: AppSpacing.xs) {
                                    Image(systemName: habit.symbolName)
                                        .foregroundStyle(habit.colorToken.color)
                                    Text(habit.name)
                                        .font(AppTypography.subheadline)
                                        .lineLimit(1)
                                        .foregroundStyle(AppColors.primaryText)
                                }
                                .frame(width: 100, alignment: .leading)

                                ForEach(Array(habit.history.suffix(days.count).enumerated()), id: \.offset) { _, record in
                                    RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous)
                                        .fill(habit.completionRatio(for: record) > 0 ? habit.colorToken.color : habit.colorToken.color.opacity(0.15))
                                        .frame(width: 26, height: 26)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
    }
}

#Preview {
    HabitsTableView(viewModel: HabitsViewModel())
}
