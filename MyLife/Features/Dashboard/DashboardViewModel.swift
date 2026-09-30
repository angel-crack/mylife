//
//  DashboardViewModel.swift
//  MyLife
//

import Foundation

@Observable
final class DashboardViewModel: HabitProgressStore {
    private let dataProvider: DataProviding
    private let eventRepository: EventRepository
    private let habitRepository: HabitRepository

    private(set) var summary: DailySummary
    private(set) var habits: [Habit]
    private(set) var events: [Event]
    private(set) var eventErrorMessage: String?

    init(repository: EventRepository, habitRepository: HabitRepository, dataProvider: DataProviding = MockDataService()) {
        self.dataProvider = dataProvider
        self.eventRepository = repository
        self.habitRepository = habitRepository
        let summary = dataProvider.dailySummary(for: Date())
        self.summary = summary
        self.habits = (try? habitRepository.fetchHabits()) ?? summary.habits
        self.events = []
        self.eventErrorMessage = nil
        loadEvents()
    }

    func refresh() {
        summary = dataProvider.dailySummary(for: Date())
        habits = (try? habitRepository.fetchHabits()) ?? summary.habits
        loadEvents()
    }

    func toggleCompletion(for habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        switch habits[index].kind {
        case .boolean:
            habits[index].todayValue = habits[index].todayValue >= 1 ? 0 : 1
        case .metric:
            habits[index].todayValue += 1
        }
        try? habitRepository.save(habits[index])
    }

    func setValue(for habit: Habit, date: Date, value: Double) {
        guard let habitIndex = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        guard let dayIndex = habits[habitIndex].history.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) else { return }
        habits[habitIndex].history[dayIndex].value = value
        try? habitRepository.save(habits[habitIndex])
    }

    var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    var sleepDurationText: String {
        summary.sleepSession?.duration.hoursAndMinutesString ?? "--"
    }

    var stepsText: String {
        summary.stepCount.formatted()
    }

    var totalSpendingText: String {
        let total = summary.transactions.reduce(Decimal(0)) { $0 + $1.amount }
        return total.formatted(.currency(code: "USD"))
    }

    var todaysEvents: [Event] {
        events.filter { Calendar.current.isDate($0.timestamp, inSameDayAs: Date()) }
    }

    var incompleteHabits: [Habit] {
        habits.filter { !$0.isCompletedToday }
    }

    var habitsProgressText: String {
        "\(habits.filter(\.isCompletedToday).count)/\(habits.count)"
    }

    var habitsProgress: Double {
        guard !habits.isEmpty else { return 0 }
        return Double(habits.filter(\.isCompletedToday).count) / Double(habits.count)
    }

    private func loadEvents() {
        do {
            events = try eventRepository.fetchEvents()
            eventErrorMessage = nil
        } catch {
            events = []
            eventErrorMessage = "Unable to load activity: \(error.localizedDescription)"
        }
    }
}
