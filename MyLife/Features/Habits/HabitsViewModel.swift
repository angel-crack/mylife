//
//  HabitsViewModel.swift
//  MyLife
//

import Foundation
import SwiftData

enum HabitsViewMode: String, CaseIterable {
    case cards
    case table
}

@Observable
final class HabitsViewModel: HabitProgressStore {
    private let dataProvider: DataProviding
    private let habitRepository: HabitRepository

    private(set) var habits: [Habit]
    @ObservationIgnored private var habitsObserver: NSObjectProtocol?
    var viewMode: HabitsViewMode = .cards

    init(repository: HabitRepository? = nil, dataProvider: DataProviding = MockDataService()) {
        self.dataProvider = dataProvider
        self.habitRepository = repository ?? Self.previewRepository()
        let mockHabits = dataProvider.dailySummary(for: Date()).habits
        self.habits = (try? self.habitRepository.fetchHabits()) ?? mockHabits
        observeHabitChanges()
    }

    deinit {
        if let habitsObserver { NotificationCenter.default.removeObserver(habitsObserver) }
    }

    /// Any save or delete of a habit, from any screen, reloads this copy (keeps Dashboard and Habits in sync).
    private func observeHabitChanges() {
        habitsObserver = NotificationCenter.default.addObserver(forName: HabitRepository.didChange, object: habitRepository, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let fresh = self.habitRepository.reload(keepingOrderOf: self.habits), fresh != self.habits else { return }
                self.habits = fresh
            }
        }
    }

    func toggleCompletion(for habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }), !habits[index].isAutomatic else { return }
        switch habits[index].kind {
        case .boolean:
            habits[index].todayValue = habits[index].todayValue >= 1 ? 0 : 1
        case .metric:
            habits[index].todayValue += 1
        }
        try? habitRepository.save(habits[index])
    }

    func setTodayValue(for habit: Habit, value: Double) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }), !habits[index].isAutomatic else { return }
        habits[index].todayValue = value
        try? habitRepository.save(habits[index])
    }

    /// Sets the recorded value for any day in `habit`'s history (used by the week editor).
    func setValue(for habit: Habit, date: Date, value: Double) {
        // Automatic habits are filled from their source, never by hand.
        guard let habitIndex = habits.firstIndex(where: { $0.id == habit.id }), !habits[habitIndex].isAutomatic else { return }
        // A new day since the habits were loaded: add the missing days first.
        habits[habitIndex] = habits[habitIndex].rolledForward()
        guard let dayIndex = habits[habitIndex].history.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) else { return }
        habits[habitIndex].history[dayIndex].value = value
        try? habitRepository.save(habits[habitIndex])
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
        try? habitRepository.save(habit)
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
            history: existing.history,
            autoLink: existing.autoLink
        )
        try? habitRepository.save(habits[index])
    }

    /// Adds (or, with `replacing`, reconfigures) a Habit Store habit and fills it right away.
    func saveAutoHabit(_ template: AutoHabitTemplate, settings: [String: Double], name: String, color: HabitColorToken, replacing existing: Habit? = nil) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let history = existing?.history ?? (0..<30).reversed().map { offset in
            HabitDayRecord(date: calendar.date(byAdding: .day, value: -offset, to: today) ?? today, value: 0)
        }
        let habit = Habit(
            id: existing?.id ?? UUID(),
            name: name,
            descriptionText: template.summary,
            icon: .symbol(template.symbol),
            colorToken: color,
            direction: template.direction,
            category: template.category,
            streakObjective: .daily,
            kind: template.kind(settings),
            history: history,
            autoLink: AutoHabitLink(templateId: template.id, settings: settings)
        )
        if let index = habits.firstIndex(where: { $0.id == habit.id }) { habits[index] = habit } else { habits.append(habit) }
        try? habitRepository.save(habit)
        Task { await AutoHabitEngine.shared.sync() }
    }

    func deleteHabit(_ id: UUID) {
        guard let habit = habits.first(where: { $0.id == id }) else { return }
        habits.removeAll { $0.id == id }
        try? habitRepository.delete(habit)
    }

    /// The dates represented by the last 7 entries of each habit's history, oldest first.
    var recentDays: [Date] {
        let calendar = Calendar.current
        return (0..<7).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: Date())
        }
    }

    private static func previewRepository() -> HabitRepository {
        let container = try! ModelContainer(for: PersistedHabit.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return HabitRepository(modelContext: container.mainContext)
    }
}
