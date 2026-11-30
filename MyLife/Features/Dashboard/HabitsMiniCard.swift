//
//  HabitsMiniCard.swift
//  MyLife
//
//  Today's habits on the Dashboard, marked right there:
//  • yes/no → tap toggles done;
//  • small counts (8 glasses) → each tap adds one, the icon fills up 1/8 at a time;
//  • time or big amounts → tap completes; long press opens a quick input.
//  Long press on any habit opens the quick panel (with "Edit past days").
//

import SwiftUI

struct HabitsMiniCard: View {
    let habits: [Habit]
    let progress: Double
    let progressText: String
    let habitStore: any HabitProgressStore

    @Environment(TabSelectionStore.self) private var tabSelection
    @State private var quickInput: Habit?
    @State private var page = 0

    private let pageSize = 4

    var body: some View {
        AppCard(fillsHeight: true) {
            header
            if habits.isEmpty {
                Text("No habits yet")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(pages.indices, id: \.self) { index in
                                grid(pages[index], size: proxy.size)
                                    .frame(width: proxy.size.width, height: proxy.size.height)
                                    .id(index)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: Binding(get: { page }, set: { page = $0 ?? 0 }))
                }
            }
        }
        .sheet(item: $quickInput) { habit in
            HabitQuickInputSheet(habitId: habit.id, store: habitStore)
                .presentationDetents([.height(380), .medium])
        }
    }

    private var header: some View {
        Button { tabSelection.selection = .habits } label: {
            HStack(spacing: AppSpacing.sm) {
                ProgressRing(progress: progress, tint: .teal, lineWidth: 3)
                    .frame(width: 18, height: 18)
                Text("Habits")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
                Spacer(minLength: 0)
                Text(progressText)
                    .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(AppColors.primaryText)
                if pages.count > 1 {
                    Text("\(page + 1)/\(pages.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func grid(_ items: [Habit], size: CGSize) -> some View {
        let spacing = AppSpacing.sm
        let cell = CGSize(width: (size.width - spacing) / 2, height: (size.height - spacing) / 2)
        return VStack(spacing: spacing) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(0..<2, id: \.self) { col in
                        let i = row * 2 + col
                        if i < items.count {
                            HabitCell(habit: items[i], onTap: { tap(items[i]) }, onLongPress: { quickInput = items[i] })
                                .frame(width: cell.width, height: cell.height)
                        } else {
                            Color.clear.frame(width: cell.width, height: cell.height)
                        }
                    }
                }
            }
        }
    }

    private var pages: [[Habit]] {
        stride(from: 0, to: habits.count, by: pageSize).map { Array(habits[$0..<min($0 + pageSize, habits.count)]) }
    }

    private func tap(_ habit: Habit) {
        let today = Calendar.current.startOfDay(for: Date())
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
        habitStore.setValue(for: habit, date: today, value: value)
    }
}

/// One habit: its icon fills from the bottom with today's progress.
private struct HabitCell: View {
    let habit: Habit
    let onTap: () -> Void
    let onLongPress: () -> Void

    var body: some View {
        let color = habit.colorToken.color
        let progress = habit.progressToday
        let done = habit.isCompletedToday
        Button(action: onTap) {
            VStack(spacing: 2) {
                FillingIcon(icon: habit.icon, color: color, progress: progress)
                    .font(.system(size: 24, weight: .semibold))
                    .frame(maxHeight: .infinity)
                Text(caption)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(done ? color : AppColors.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.vertical, AppSpacing.xs)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(color.opacity(done ? 0.26 : 0.12), in: RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(color)
                        .padding(4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            Haptics.rigid()
            onLongPress()
        })
        .accessibilityLabel("\(habit.name), \(caption)")
        .accessibilityHint("Tap to log, touch and hold for more")
    }

    private var caption: String {
        switch habit.tapBehavior {
        case .toggle:
            return habit.isCompletedToday ? "Done" : "Tap"
        case .increment:
            return "\(Int(habit.todayValue))/\(Int(habit.target))"
        case .complete:
            let unit = habit.unit ?? ""
            return "\(habit.todayValue.formatted(.number.precision(.fractionLength(0...1))))/\(habit.target.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
        }
    }
}

/// The icon drawn faint, with a solid copy revealed from the bottom up to `progress`.
struct FillingIcon: View {
    let icon: HabitIcon
    let color: Color
    let progress: Double

    var body: some View {
        ZStack {
            HabitIconView(icon: icon)
                .foregroundStyle(color.opacity(0.28))
                .saturation(isEmoji ? 0 : 1)
                .opacity(isEmoji ? 0.45 : 1)
            HabitIconView(icon: icon)
                .foregroundStyle(color)
                .mask {
                    GeometryReader { geo in
                        Rectangle()
                            .frame(height: geo.size.height * min(max(progress, 0), 1))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
        }
        .animation(.spring(duration: 0.35), value: progress)
    }

    private var isEmoji: Bool {
        if case .emoji = icon { return true }
        return false
    }
}

/// Long-press panel: set today's value precisely, or open the past-days editor.
struct HabitQuickInputSheet: View {
    let habitId: UUID
    let store: any HabitProgressStore

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var editingPast = false
    @FocusState private var focused: Bool

    private var habit: Habit? { store.habits.first { $0.id == habitId } }
    private var today: Date { Calendar.current.startOfDay(for: Date()) }

    var body: some View {
        NavigationStack {
            if let habit {
                VStack(spacing: AppSpacing.lg) {
                    HStack(spacing: AppSpacing.md) {
                        FillingIcon(icon: habit.icon, color: habit.colorToken.color, progress: habit.progressToday)
                            .font(.system(size: 34, weight: .semibold))
                            .frame(width: 52, height: 52)
                            .background(habit.colorToken.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(habit.name).font(AppTypography.headline)
                            Text(statusText(habit)).font(AppTypography.subheadline).foregroundStyle(AppColors.secondaryText)
                        }
                        Spacer()
                    }

                    controls(habit)

                    Button {
                        editingPast = true
                    } label: {
                        Label("Edit past days", systemImage: "calendar")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Spacer(minLength: 0)
                }
                .padding()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .sheet(isPresented: $editingPast) { HabitWeekEditorView(habit: habit, viewModel: store) }
            }
        }
    }

    @ViewBuilder
    private func controls(_ habit: Habit) -> some View {
        switch habit.tapBehavior {
        case .toggle:
            Button {
                set(habit, habit.isCompletedToday ? 0 : 1)
            } label: {
                Label(habit.isCompletedToday ? "Mark as not done" : "Mark as done",
                      systemImage: habit.isCompletedToday ? "arrow.uturn.backward" : "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(habit.colorToken.color)

        case .increment:
            HStack(spacing: AppSpacing.xl) {
                stepButton("minus", habit) { set(habit, max(habit.todayValue - 1, 0)) }
                Text("\(Int(habit.todayValue)) / \(Int(habit.target))")
                    .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                    .frame(minWidth: 110)
                stepButton("plus", habit) { set(habit, habit.todayValue + 1) }
            }
            Text(habit.unit ?? "").font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)

        case .complete:
            HStack {
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .onSubmit { commit(habit) }
                Text("/ \(habit.target.formatted()) \(habit.unit ?? "")")
                    .font(AppTypography.headline)
                    .foregroundStyle(AppColors.secondaryText)
            }
            .onAppear { text = habit.todayValue == 0 ? "" : habit.todayValue.formatted(.number.grouping(.never)) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppSpacing.sm) {
                    ForEach(quickChips(habit), id: \.label) { chip in
                        Button(chip.label) { set(habit, chip.value(habit.todayValue)) }
                            .buttonStyle(.bordered)
                            .tint(habit.colorToken.color)
                    }
                }
            }
            HStack {
                Button("Clear", role: .destructive) { set(habit, 0) }
                    .buttonStyle(.bordered)
                Button("Save") { commit(habit) }
                    .buttonStyle(.bordered)
                Button("Complete") { set(habit, habit.target) }
                    .buttonStyle(.borderedProminent)
                    .tint(habit.colorToken.color)
            }
        }
    }

    private struct Chip { let label: String; let value: (Double) -> Double }

    private func quickChips(_ habit: Habit) -> [Chip] {
        if habit.isTimeBased {
            return [5, 10, 15, 30].map { m in Chip(label: "+\(m) \(habit.unit ?? "")") { $0 + Double(m) } }
        }
        return [0.25, 0.5, 0.75].map { share in
            Chip(label: "\(Int(share * 100))%") { _ in (habit.target * share).rounded() }
        }
    }

    private func stepButton(_ symbol: String, _ habit: Habit, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.bold))
                .frame(width: 52, height: 52)
                .background(habit.colorToken.color.opacity(0.15), in: Circle())
                .foregroundStyle(habit.colorToken.color)
        }
        .buttonStyle(.plain)
    }

    private func statusText(_ habit: Habit) -> String {
        if habit.isCompletedToday { return "Done today" }
        switch habit.tapBehavior {
        case .toggle: return "Not done yet today"
        default: return "\(habit.todayValue.formatted()) of \(habit.target.formatted()) \(habit.unit ?? "") today"
        }
    }

    private func commit(_ habit: Habit) {
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value >= 0 else { return }
        set(habit, value)
        focused = false
    }

    private func set(_ habit: Habit, _ value: Double) {
        value >= habit.target ? Haptics.medium() : Haptics.light()
        store.setValue(for: habit, date: today, value: value)
        if habit.tapBehavior == .complete { text = value == 0 ? "" : value.formatted(.number.grouping(.never)) }
    }
}

// MARK: - Preview

#Preview {
    let store = HabitsViewModel()
    return HabitsMiniCard(habits: store.habits, progress: 0.6, progressText: "5/8", habitStore: store)
        .frame(width: 180, height: 200)
        .padding()
        .environment(TabSelectionStore())
}
