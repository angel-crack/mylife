//
//  TodayHabits.swift
//  MyLife
//
//  Today's habits as circles, marked right there:
//  • yes/no → tap toggles done;
//  • small counts (8 glasses) → each tap adds one, the ring fills up;
//  • time or big amounts → tap completes.
//  Long press opens the quick panel (with "Edit past days").
//

import SwiftUI

struct TodayHabits: View {
    let habits: [Habit]
    let store: any HabitProgressStore
    @State private var quickInput: Habit?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: AppSpacing.xs, alignment: .top)], spacing: AppSpacing.md) {
            ForEach(habits) { habit in
                HabitCircle(habit: habit, onTap: { tap(habit) }, onLongPress: { quickInput = habit })
            }
        }
        .padding(.vertical, AppSpacing.md)
        .padding(.horizontal, AppSpacing.sm)
        .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(.snappy, value: habits.map(\.id))
        .sheet(item: $quickInput) { habit in
            HabitQuickInputSheet(habitId: habit.id, store: store)
                .presentationDetents([.height(380), .medium])
        }
    }

    private func tap(_ habit: Habit) {
        // Automatic habits fill themselves: a tap shows where the value comes from.
        if habit.isAutomatic {
            Haptics.light()
            quickInput = habit
            return
        }
        let value: Double
        switch habit.tapBehavior {
        case .toggle:
            value = habit.isCompletedToday ? 0 : 1
        case .increment:
            guard habit.todayValue < habit.target else { Haptics.rigid(); return }
            value = habit.todayValue + 1
        case .complete:
            value = habit.isCompletedToday ? 0 : habit.target
        }
        value >= habit.target ? Haptics.medium() : Haptics.light()
        store.setValue(for: habit, date: Calendar.current.startOfDay(for: Date()), value: value)
    }
}

/// A ring that fills with today's progress; solid with a check once done.
private struct HabitCircle: View {
    let habit: Habit
    let onTap: () -> Void
    let onLongPress: () -> Void

    var body: some View {
        let done = habit.isCompletedToday
        VStack(spacing: 6) {
            ZStack {
                if done {
                    Circle().fill(AppColors.accent)
                    Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                } else {
                    Circle().strokeBorder(AppColors.secondaryText.opacity(0.35), lineWidth: 2.5)
                    Circle().inset(by: 1.25).trim(from: 0, to: habit.progressToday)
                        .stroke(AppColors.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    HabitIconView(icon: habit.icon).font(.system(size: 17, weight: .medium)).foregroundStyle(.primary)
                }
            }
            .frame(width: 44, height: 44)
            VStack(spacing: 1) {
                Text(habit.name).lineLimit(2).multilineTextAlignment(.center)
                    .foregroundStyle(done ? .secondary : .primary)
                if !done, let count { Text(count).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
            }
            .font(.caption2)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .animation(.spring(duration: 0.35), value: habit.todayValue)
        .onTapGesture(perform: onTap)
        .onLongPressGesture(minimumDuration: 0.45) {
            Haptics.rigid()
            onLongPress()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(habit.name)
        .accessibilityValue(done ? tr("Done") : count ?? (habit.isAutomatic ? tr("Fills by itself, not done yet") : tr("To do")))
        .accessibilityHint("Tap to log, touch and hold for more")
        .accessibilityAction(named: "More options", onLongPress)
    }

    private var count: String? {
        guard case .metric(let target, _) = habit.kind else { return nil }
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))
        return "\(habit.todayValue.formatted(number))/\(target.formatted(number))"
    }
}
