//
//  HabitWeekEditorView.swift
//  MyLife
//
//  Opened via long-press on a habit card: pick any day in the last 7 days
//  and edit its recorded value (a yes/no toggle, or a wheel/stepper/typed
//  number for metric habits).
//

import SwiftUI

struct HabitWeekEditorView: View {
    let habit: Habit
    let viewModel: any HabitProgressStore

    @Environment(\.dismiss) private var dismiss
    @State private var selectedDate = Calendar.current.startOfDay(for: Date())
    @State private var isTypingValue = false
    @State private var typedValueText = ""

    private var currentHabit: Habit {
        viewModel.habits.first { $0.id == habit.id } ?? habit
    }

    private var weekDates: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: today)
        }
    }

    private var selectedValue: Double {
        currentHabit.history.first { Calendar.current.isDate($0.date, inSameDayAs: selectedDate) }?.value ?? 0
    }

    private var selectedDayLabel: String {
        Calendar.current.isDateInToday(selectedDate)
            ? tr("Today")
            : selectedDate.formatted(.dateTime.weekday(.wide).day().month())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: AppSpacing.lg) {
                weekSelector

                Divider()

                switch currentHabit.kind {
                case .boolean:
                    booleanEditor
                case .metric(let target, let unit):
                    metricEditor(target: target, unit: trKnown(unit))
                }

                Spacer()
            }
            .padding()
            .navigationTitle(currentHabit.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var weekSelector: some View {
        HStack(spacing: AppSpacing.sm) {
            ForEach(weekDates, id: \.self) { date in
                dayButton(for: date)
            }
        }
    }

    private func dayButton(for date: Date) -> some View {
        let isSelected = Calendar.current.isDate(date, inSameDayAs: selectedDate)
        let record = currentHabit.history.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
        let ratio = record.map { currentHabit.completionRatio(for: $0) } ?? 0

        return Button {
            selectedDate = date
            isTypingValue = false
        } label: {
            VStack(spacing: 4) {
                Text(date.weekdayLetter)
                    .font(.caption2)
                    .foregroundStyle(AppColors.secondaryText)
                Text(date.dayNumberText)
                    .font(.subheadline.bold())
                    .foregroundStyle(isSelected ? .white : AppColors.primaryText)
                    .frame(width: 32, height: 32)
                    .background(
                        isSelected ? currentHabit.colorToken.color : (ratio > 0 ? currentHabit.colorToken.color.opacity(0.15) : Color.clear),
                        in: Circle()
                    )
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var booleanEditor: some View {
        VStack(spacing: AppSpacing.md) {
            Text(selectedDayLabel)
                .font(AppTypography.subheadline)
                .foregroundStyle(AppColors.secondaryText)

            Button {
                Haptics.light()
                viewModel.setValue(for: currentHabit, date: selectedDate, value: selectedValue >= 1 ? 0 : 1)
            } label: {
                Image(systemName: selectedValue >= 1 ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 64))
                    .foregroundStyle(selectedValue >= 1 ? currentHabit.colorToken.color : AppColors.secondaryText)
            }
            .buttonStyle(.plain)

            Text(selectedValue >= 1 ? "Completed" : "Not completed")
                .font(AppTypography.headline)
                .foregroundStyle(AppColors.primaryText)
        }
    }

    private func metricEditor(target: Double, unit: String) -> some View {
        VStack(spacing: AppSpacing.md) {
            Text(selectedDayLabel)
                .font(AppTypography.subheadline)
                .foregroundStyle(AppColors.secondaryText)

            if isTypingValue {
                TextField("Value", text: $typedValueText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 44, weight: .bold))
                    .frame(width: 140)

                Button("Done") { commitTypedValue() }
                    .buttonStyle(.borderedProminent)
            } else {
                HStack(spacing: AppSpacing.lg) {
                    Button {
                        Haptics.light()
                        viewModel.setValue(for: currentHabit, date: selectedDate, value: max(0, selectedValue - 1))
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(currentHabit.colorToken.color)
                    }
                    .buttonStyle(.plain)

                    Picker(
                        "Value",
                        selection: Binding(
                            get: { Int(selectedValue) },
                            set: { viewModel.setValue(for: currentHabit, date: selectedDate, value: Double($0)) }
                        )
                    ) {
                        ForEach(0...max(Int(target) * 2, 20), id: \.self) { number in
                            Text("\(number)").tag(number)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 100, height: 100)
                    .clipped()

                    Button {
                        Haptics.light()
                        viewModel.setValue(for: currentHabit, date: selectedDate, value: selectedValue + 1)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(currentHabit.colorToken.color)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    typedValueText = String(format: "%g", selectedValue)
                    isTypingValue = true
                } label: {
                    Text("\(Int(selectedValue)) \(unit)")
                        .font(AppTypography.headline)
                        .foregroundStyle(currentHabit.colorToken.color)
                }
                .buttonStyle(.plain)
            }

            Text("Target: \(Int(target)) \(unit)")
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)
        }
    }

    private func commitTypedValue() {
        if let value = Double(typedValueText) {
            viewModel.setValue(for: currentHabit, date: selectedDate, value: max(0, value))
        }
        isTypingValue = false
    }
}

#Preview {
    let viewModel = HabitsViewModel()
    return HabitWeekEditorView(habit: viewModel.habits[0], viewModel: viewModel)
}
