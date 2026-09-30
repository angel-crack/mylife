//
//  MockDataService.swift
//  MyLife
//

import Foundation

/// Generates a realistic, self-consistent day of data.
/// This is the only data source implementation for now; future services
/// (HealthKit, Core Location, Shortcuts, AWS) will conform to `DataProviding`
/// the same way.
final class MockDataService: DataProviding {

    func dailySummary(for date: Date = Date()) -> DailySummary {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)

        func time(_ hour: Int, _ minute: Int, dayOffset: Int = 0) -> Date {
            calendar.date(byAdding: .day, value: dayOffset, to: startOfDay)
                .flatMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
                ?? startOfDay
        }

        // Sleep: last night 23:02 -> this morning 06:58
        let sleep = SleepSession(startDate: time(23, 2, dayOffset: -1), endDate: time(6, 58))

        // Trips: to work in the morning, back home in the evening.
        let trips = [
            Trip(startDate: time(8, 2), endDate: time(8, 41), originName: "Home", destinationName: "Work", mode: .driving),
            Trip(startDate: time(17, 32), endDate: time(20, 1), originName: "Work", destinationName: "Home", mode: .driving)
        ]

        // One workout in the evening
        let workouts = [
            Workout(type: .strength, startDate: time(18, 5), endDate: time(19, 32), caloriesBurned: 540, distanceMeters: nil)
        ]

        // Several expenses through the day
        let transactions = [
            Transaction(date: time(8, 15), amount: 6.50, category: .food, merchant: "Corner Cafe"),
            Transaction(date: time(12, 15), amount: 14.20, category: .food, merchant: "Lunch Spot"),
            Transaction(date: time(19, 30), amount: 42.30, category: .shopping, merchant: "Grocery Store"),
            Transaction(date: time(21, 0), amount: 12.99, category: .entertainment, merchant: "Streaming Co.")
        ]

        // Habit progress, with 30 days of history for the heatmap/table views.
        let habitDaysCount = 30

        func booleanHistory(seed: Int, completedToday: Bool) -> [HabitDayRecord] {
            (0..<habitDaysCount).reversed().map { offset in
                let day = calendar.date(byAdding: .day, value: -offset, to: startOfDay) ?? startOfDay
                let completed = offset == 0 ? completedToday : (offset + seed) % 3 != 0
                return HabitDayRecord(date: day, value: completed ? 1 : 0)
            }
        }

        func metricHistory(seed: Int, todayValue: Double) -> [HabitDayRecord] {
            let pattern: [Double] = [8, 7, 0, 8, 6, 8, 5]
            return (0..<habitDaysCount).reversed().map { offset in
                let day = calendar.date(byAdding: .day, value: -offset, to: startOfDay) ?? startOfDay
                let value = offset == 0 ? todayValue : pattern[(offset + seed) % pattern.count]
                return HabitDayRecord(date: day, value: value)
            }
        }

        let habits = [
            Habit(name: "Drink water", icon: .symbol("drop.fill"), colorToken: .blue, direction: .build, category: .health, streakObjective: .daily, kind: .metric(target: 8, unit: "glasses"), history: metricHistory(seed: 0, todayValue: 6)),
            Habit(name: "Read", icon: .symbol("book.fill"), colorToken: .purple, direction: .build, category: .productivity, streakObjective: .daily, kind: .boolean, history: booleanHistory(seed: 1, completedToday: true)),
            Habit(name: "Meditate", icon: .symbol("brain.head.profile"), colorToken: .teal, direction: .build, category: .mindfulness, streakObjective: .daily, kind: .boolean, history: booleanHistory(seed: 2, completedToday: true)),
            Habit(name: "Stretch", icon: .symbol("figure.flexibility"), colorToken: .green, direction: .build, category: .fitness, streakObjective: .daily, kind: .boolean, history: booleanHistory(seed: 3, completedToday: true)),
            Habit(name: "No sugar", icon: .symbol("cube.fill"), colorToken: .purple, direction: .quit, category: .health, streakObjective: .daily, kind: .boolean, history: booleanHistory(seed: 4, completedToday: true)),
            Habit(name: "Journal", icon: .symbol("pencil.and.list.clipboard"), colorToken: .amber, direction: .build, category: .mindfulness, streakObjective: .daily, kind: .boolean, history: booleanHistory(seed: 5, completedToday: true)),
            Habit(name: "Walk 8k steps", icon: .symbol("figure.walk"), colorToken: .blue, direction: .build, category: .fitness, streakObjective: .daily, kind: .boolean, history: booleanHistory(seed: 6, completedToday: false)),
            Habit(name: "Sleep by 11pm", icon: .symbol("moon.fill"), colorToken: .red, direction: .build, category: .health, streakObjective: .daily, kind: .boolean, history: booleanHistory(seed: 7, completedToday: false))
        ]

        // Chronological events derived from the raw data above, built through
        // EventFactory the same way a real HealthKit/Core Location/Shortcuts
        // collector eventually will.
        var events: [Event] = [
            EventFactory.create(type: .sleepStarted, source: .healthKit, timestamp: sleep.startDate, sourceEventId: "mock-sleep-started"),
            EventFactory.create(type: .sleepEnded, source: .healthKit, timestamp: sleep.endDate, sourceEventId: "mock-sleep-ended"),
            EventFactory.create(type: .tripStarted, source: .coreLocation, timestamp: trips[0].startDate, sourceEventId: "mock-morning-trip-started"),
            EventFactory.create(type: .arrivedAtPlace, source: .coreLocation, timestamp: trips[0].endDate, sourceEventId: "mock-work-arrival"),
            EventFactory.create(type: .habitCompleted, source: .mock, timestamp: time(7, 30), sourceEventId: "mock-habit-completed"),
            EventFactory.create(type: .tripStarted, source: .coreLocation, timestamp: trips[1].startDate, sourceEventId: "mock-evening-trip-started"),
            EventFactory.create(
                type: .workoutStarted,
                source: .healthKit,
                timestamp: workouts[0].startDate,
                sourceEventId: "mock-workout-started",
                payload: WorkoutPayload(activity: workouts[0].type.rawValue, duration: workouts[0].duration, calories: workouts[0].caloriesBurned ?? 0)
            ),
            EventFactory.create(
                type: .workoutEnded,
                source: .healthKit,
                timestamp: workouts[0].endDate,
                sourceEventId: "mock-workout-ended",
                payload: WorkoutPayload(activity: workouts[0].type.rawValue, duration: workouts[0].duration, calories: workouts[0].caloriesBurned ?? 0)
            ),
            EventFactory.create(type: .arrivedAtPlace, source: .coreLocation, timestamp: trips[1].endDate, sourceEventId: "mock-home-arrival")
        ]
        events.append(contentsOf: transactions.map {
            EventFactory.create(type: .expenseDetected, source: .mock, timestamp: $0.date, sourceEventId: "mock-expense-\($0.id.uuidString)")
        })
        events.sort { $0.timestamp < $1.timestamp }

        return DailySummary(
            date: startOfDay,
            sleepSession: sleep,
            stepCount: 8_421,
            workouts: workouts,
            trips: trips,
            transactions: transactions,
            habits: habits,
            events: events
        )
    }
}
