//
//  HabitCard.swift
//  MyLife
//

import SwiftUI

struct HabitCard: View {
    let habit: Habit
    let viewModel: HabitsViewModel

    @State private var isPresentingWeekEditor = false
    @State private var cardScale: CGFloat = 1

    var body: some View {
        NavigationLink {
            HabitDetailView(habitID: habit.id, viewModel: viewModel)
        } label: {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                HStack(spacing: AppSpacing.md) {
                    iconBadge

                    VStack(alignment: .leading, spacing: 2) {
                        Text(habit.name)
                            .font(AppTypography.headline)
                            .foregroundStyle(AppColors.primaryText)
                        if case .metric(let target, let unit) = habit.kind {
                            Text("\(Int(habit.todayValue))/\(Int(target)) \(trKnown(unit))")
                                .font(AppTypography.caption)
                                .foregroundStyle(AppColors.secondaryText)
                        }
                    }

                    Spacer()

                    indicatorButton
                }

                HabitHeatmapGrid(habit: habit)
            }
            .padding(AppSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .scaleEffect(cardScale)
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                Haptics.rigid()
                withAnimation(.easeOut(duration: 0.12)) {
                    cardScale = 1.03
                }
                withAnimation(.easeInOut(duration: 0.15).delay(0.12)) {
                    cardScale = 1
                }
                isPresentingWeekEditor = true
            }
        )
        .sheet(isPresented: $isPresentingWeekEditor) {
            HabitWeekEditorView(habit: habit, viewModel: viewModel)
        }
    }

    private var iconBadge: some View {
        HabitIconView(icon: habit.icon)
            .font(.headline)
            .foregroundStyle(habit.colorToken.color)
            .frame(width: 36, height: 36)
            .background(habit.colorToken.color.opacity(0.15), in: RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
    }

    /// A nested button so tapping the checkbox/ring registers today's progress
    /// without triggering the surrounding NavigationLink to the detail screen.
    @ViewBuilder
    private var indicatorButton: some View {
        if habit.isAutomatic {
            // Filled from its source (Habit Store): shown, not tappable.
            indicator
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "sparkles").font(.system(size: 9, weight: .bold)).foregroundStyle(habit.colorToken.color).offset(x: 4, y: -4)
                }
                .accessibilityLabel("Filled automatically")
        } else {
            manualIndicatorButton
        }
    }

    private var manualIndicatorButton: some View {
        Button {
            switch habit.kind {
            case .boolean:
                Haptics.light()
            case .metric:
                Haptics.medium()
            }
            viewModel.toggleCompletion(for: habit)
        } label: {
            indicator
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var indicator: some View {
        switch habit.kind {
        case .boolean:
            Image(systemName: habit.isCompletedToday ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(habit.isCompletedToday ? habit.colorToken.color : AppColors.secondaryText)
        case .metric(let target, _):
            ZStack {
                ProgressRing(progress: habit.progressToday, tint: habit.colorToken.color, lineWidth: 4)
                Image(systemName: habit.todayValue >= target ? "checkmark" : "plus")
                    .font(.caption.bold())
                    .foregroundStyle(habit.colorToken.color)
            }
            .frame(width: 32, height: 32)
        }
    }
}

#Preview {
    NavigationStack {
        VStack(spacing: AppSpacing.md) {
            HabitCard(
                habit: Habit(name: "No Sugar", icon: .symbol("cube.fill"), colorToken: .purple, kind: .boolean, history: (0..<30).map { _ in HabitDayRecord(date: Date(), value: Bool.random() ? 1 : 0) }),
                viewModel: HabitsViewModel()
            )
            HabitCard(
                habit: Habit(name: "Drink Water", icon: .symbol("drop.fill"), colorToken: .blue, kind: .metric(target: 8, unit: "glasses"), history: (0..<30).map { _ in HabitDayRecord(date: Date(), value: Double.random(in: 0...9)) }),
                viewModel: HabitsViewModel()
            )
        }
        .padding()
    }
}
