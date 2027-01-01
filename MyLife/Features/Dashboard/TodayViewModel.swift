//
//  TodayViewModel.swift
//  MyLife
//

import Foundation

@Observable
final class TodayViewModel: HabitProgressStore {
    private let eventRepository: EventRepository
    private let habitRepository: HabitRepository

    private(set) var habits: [Habit]
    @ObservationIgnored private var habitsObserver: NSObjectProtocol?
    private(set) var events: [Event]
    private(set) var eventErrorMessage: String?

    init(repository: EventRepository, habitRepository: HabitRepository) {
        self.eventRepository = repository
        self.habitRepository = habitRepository
        self.habits = (try? habitRepository.fetchHabits()) ?? []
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
        habits = (try? habitRepository.fetchHabits()) ?? []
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

    /// Today's real activity (the sample events from first launch are left out, as in the Timeline).
    var todaysEvents: [Event] {
        events.filter { !$0.isSample && Calendar.current.isDate($0.timestamp, inSameDayAs: Date()) }
    }

    var doneHabits: Int { habits.filter(\.isCompletedToday).count }

    private func loadEvents() {
        do {
            events = try eventRepository.fetchEvents()
            eventErrorMessage = nil
        } catch {
            events = []
            eventErrorMessage = tr("Unable to load activity: \(error.localizedDescription)")
        }
    }
}
