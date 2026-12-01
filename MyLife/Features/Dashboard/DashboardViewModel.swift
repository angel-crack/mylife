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
    @ObservationIgnored private var habitsObserver: NSObjectProtocol?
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

    func refresh() {
        summary = dataProvider.dailySummary(for: Date())
        habits = (try? habitRepository.fetchHabits()) ?? summary.habits
        loadEvents()
    }

    func setValue(for habit: Habit, date: Date, value: Double) {
        // Automatic habits are filled from their source, never by hand.
        guard let habitIndex = habits.firstIndex(where: { $0.id == habit.id }), !habits[habitIndex].isAutomatic else { return }
        // A new day since the habits were loaded: add the missing days first.
        habits[habitIndex] = habits[habitIndex].rolledForward()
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

    /// Today's real activity (the sample events from first launch are left out, as in the Timeline).
    var todaysEvents: [Event] {
        events.filter { !$0.isSample && Calendar.current.isDate($0.timestamp, inSameDayAs: Date()) }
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
