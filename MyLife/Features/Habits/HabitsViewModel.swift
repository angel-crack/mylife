//
//  HabitsViewModel.swift
//  MyLife
//

import Foundation

enum HabitsViewMode: String, CaseIterable {
    case cards
    case table
}

@Observable
final class HabitsViewModel: HabitProgressStore {
    private let dataProvider: DataProviding

    private(set) var habits: [Habit]
    var viewMode: HabitsViewMode = .cards

    init(dataProvider: DataProviding = MockDataService()) {
        self.dataProvider = dataProvider
        self.habits = dataProvider.dailySummary(for: Date()).habits
    }

    func toggleCompletion(for habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        switch habits[index].kind {
        case .boolean:
            habits[index].todayValue = habits[index].todayValue >= 1 ? 0 : 1
        case .metric:
            habits[index].todayValue += 1
        }
    }

    func setTodayValue(for habit: Habit, value: Double) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].todayValue = value
    }

    /// Sets the recorded value for any day in `habit`'s history (used by the week editor).
    func setValue(for habit: Habit, date: Date, value: Double) {
        guard let habitIndex = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        guard let dayIndex = habits[habitIndex].history.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) else { return }
        habits[habitIndex].history[dayIndex].value = value
    }

    func addHabit(from draft: NewHabitDraft) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let history = (0..<30).reversed().map { offset in
            HabitDayRecord(date: calendar.date(byAdding: .day, value: -offset, to: today) ?? today, value: 0)
        }
        let habit = Habit(
            name: draft.name,
            descriptionText: draft.description,
            icon: draft.icon,
            colorToken: draft.colorToken,
            direction: draft.direction,
            category: draft.category,
            streakObjective: draft.streakObjective,
            kind: draft.kind,
            history: history
        )
        habits.append(habit)
    }

    func updateHabit(_ id: UUID, with draft: NewHabitDraft) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        let existing = habits[index]
        habits[index] = Habit(
            id: existing.id,
            name: draft.name,
            descriptionText: draft.description,
            icon: draft.icon,
            colorToken: draft.colorToken,
            direction: draft.direction,
            category: draft.category,
            streakObjective: draft.streakObjective,
            kind: draft.kind,
            history: existing.history
        )
    }

    func deleteHabit(_ id: UUID) {
        habits.removeAll { $0.id == id }
    }

    /// The dates represented by the last 7 entries of each habit's history, oldest first.
    var recentDays: [Date] {
        let calendar = Calendar.current
        return (0..<7).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: Date())
        }
    }
}
