//
//  HabitQuickInputSheet.swift
//  MyLife
//
//  Long press on a habit in Today: set today's value precisely, or edit past days.
//

import SwiftUI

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

                    if let link = habit.autoLink, let template = AutoHabitCatalog.template(link.templateId) {
                        automaticInfo(habit, template)
                    } else {
                        controls(habit)

                        Button {
                            editingPast = true
                        } label: {
                            Label("Edit past days", systemImage: "calendar")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }

                    Spacer(minLength: 0)
                }
                .padding()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .sheet(isPresented: $editingPast) { HabitWeekEditorView(habit: habit, viewModel: store) }
            }
        }
    }

    /// Automatic habits: where the value comes from and a manual sync.
    @ViewBuilder
    private func automaticInfo(_ habit: Habit, _ template: AutoHabitTemplate) -> some View {
        let engine = AutoHabitEngine.shared
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Label("Filled automatically from \(template.source.title)", systemImage: "sparkles")
                .font(AppTypography.subheadline.weight(.semibold))
            Text(template.summary)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)
            if let reason = engine.unavailableReason(template) {
                Label(reason, systemImage: "exclamationmark.circle").font(AppTypography.caption).foregroundStyle(AppColors.warning)
            } else if let last = engine.lastSync {
                Text("Updated \(last.formatted(.relative(presentation: .named)))")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.md)
        .background(AppColors.surface, in: RoundedRectangle(cornerRadius: 12))
        Button {
            Task { await engine.sync() }
        } label: {
            Label("Sync now", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(habit.colorToken.color)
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
            Text(trKnown(habit.unit ?? "")).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)

        case .complete:
            HStack {
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .onSubmit { commit(habit) }
                Text("/ \(habit.target.formatted()) \(trKnown(habit.unit ?? ""))")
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
            return [5, 10, 15, 30].map { m in Chip(label: "+\(m) \(trKnown(habit.unit ?? ""))") { $0 + Double(m) } }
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
        if habit.isCompletedToday { return tr("Done today") }
        switch habit.tapBehavior {
        case .toggle: return tr("Not done yet today")
        default: return tr("\(habit.todayValue.formatted()) of \(habit.target.formatted()) \(trKnown(habit.unit ?? "")) today")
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
