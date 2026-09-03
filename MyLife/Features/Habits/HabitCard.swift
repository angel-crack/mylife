//
//  HabitCard.swift
//  MyLife
//

import SwiftUI

struct HabitCard: View {
    let habit: Habit
    let viewModel: HabitsViewModel

    @State private var isPresentingManualEntry = false
    @State private var manualEntryText = ""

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
                            Text("\(Int(habit.todayValue))/\(Int(target)) \(unit)")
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
        .sheet(isPresented: $isPresentingManualEntry) {
            manualEntrySheet
        }
    }

    private var iconBadge: some View {
        HabitIconView(icon: habit.icon)
            .font(.headline)
            .foregroundStyle(habit.colorToken.color)
            .frame(width: 36, height: 36)
            .background(habit.colorToken.color.opacity(0.15), in: RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
    }

    /// A nested button so tapping the checkbox/ring registers progress without
    /// triggering the surrounding NavigationLink to the detail screen.
    /// Long-pressing a metric habit opens a sheet to enter an exact value.
    private var indicatorButton: some View {
        Button {
            viewModel.toggleCompletion(for: habit)
        } label: {
            indicator
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                guard case .metric = habit.kind else { return }
                manualEntryText = String(format: "%g", habit.todayValue)
                isPresentingManualEntry = true
            }
        )
    }

    @ViewBuilder
    private var manualEntrySheet: some View {
        if case .metric(let target, let unit) = habit.kind {
            NavigationStack {
                Form {
                    Section {
                        TextField("Value", text: $manualEntryText)
                            .keyboardType(.decimalPad)
                    } header: {
                        Text("Today's \(unit)")
                    } footer: {
                        Text("Target: \(Int(target)) \(unit)")
                    }
                }
                .navigationTitle("Update Value")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { isPresentingManualEntry = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            if let value = Double(manualEntryText) {
                                viewModel.setTodayValue(for: habit, value: max(0, value))
                            }
                            isPresentingManualEntry = false
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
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
