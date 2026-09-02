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
final class HabitsViewModel {
    private let dataProvider: DataProviding

    private(set) var habits: [Habit]
    var viewMode: HabitsViewMode = .cards

    init(dataProvider: DataProviding = MockDataService()) {
        self.dataProvider = dataProvider
        self.habits = dataProvider.dailySummary(for: Date()).habits
    }

    func toggleCompletion(for habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].isCompletedToday.toggle()
    }

    /// The dates represented by each habit's `recentCompletions`, oldest first.
    var recentDays: [Date] {
        let calendar = Calendar.current
        return (0..<7).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: Date())
        }
    }
}
