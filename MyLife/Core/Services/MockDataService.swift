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

        // Trips: left home, arrived at work
        let trips = [
            Trip(startDate: time(8, 2), endDate: time(8, 41), originName: "Home", destinationName: "Work", mode: .driving)
        ]

        // Work period 09:00 - 17:30
        let workStart = time(9, 0)
        let workEnd = time(17, 30)

        // One workout in the evening
        let workouts = [
            Workout(type: .strength, startDate: time(18, 5), endDate: time(18, 50), caloriesBurned: 320, distanceMeters: nil)
        ]

        // Several expenses through the day
        let transactions = [
            Transaction(date: time(8, 15), amount: 6.50, category: .food, merchant: "Corner Cafe"),
            Transaction(date: time(12, 15), amount: 14.20, category: .food, merchant: "Lunch Spot"),
            Transaction(date: time(19, 30), amount: 42.30, category: .shopping, merchant: "Grocery Store"),
            Transaction(date: time(21, 0), amount: 12.99, category: .entertainment, merchant: "Streaming Co.")
        ]

        // Habit progress, with a week of history for the heatmap/table views.
        func history(seed: Int, completedToday: Bool) -> [Bool] {
            var days = (0..<6).map { day in (day + seed) % 3 != 0 }
            days.append(completedToday)
            return days
        }

        let habits = [
            Habit(name: "Drink water", symbolName: "drop.fill", colorToken: .blue, recentCompletions: history(seed: 0, completedToday: true)),
            Habit(name: "Read", symbolName: "book.fill", colorToken: .purple, recentCompletions: history(seed: 1, completedToday: true)),
            Habit(name: "Meditate", symbolName: "brain.head.profile", colorToken: .teal, recentCompletions: history(seed: 2, completedToday: true)),
            Habit(name: "Stretch", symbolName: "figure.flexibility", colorToken: .green, recentCompletions: history(seed: 3, completedToday: true)),
            Habit(name: "No sugar", symbolName: "cube.fill", colorToken: .purple, recentCompletions: history(seed: 4, completedToday: true)),
            Habit(name: "Journal", symbolName: "pencil.and.list.clipboard", colorToken: .amber, recentCompletions: history(seed: 5, completedToday: true)),
            Habit(name: "Walk 8k steps", symbolName: "figure.walk", colorToken: .blue, recentCompletions: history(seed: 6, completedToday: false)),
            Habit(name: "Sleep by 11pm", symbolName: "moon.fill", colorToken: .red, recentCompletions: history(seed: 7, completedToday: false))
        ]

        // Chronological events derived from the raw data above.
        var events: [Event] = [
            Event(timestamp: sleep.startDate, type: .sleepStart, title: "Sleep started"),
            Event(timestamp: sleep.endDate, type: .sleepEnd, title: "Sleep ended", subtitle: sleep.duration.hoursAndMinutesString),
            Event(timestamp: trips[0].startDate, type: .locationDeparture, title: "Left \(trips[0].originName ?? "home")"),
            Event(timestamp: trips[0].endDate, type: .locationArrival, title: "Arrived at \(trips[0].destinationName ?? "destination")"),
            Event(timestamp: workStart, type: .workStart, title: "Work started"),
            Event(timestamp: workEnd, type: .workEnd, title: "Work ended"),
            Event(timestamp: workouts[0].startDate, type: .workoutStart, title: "Workout", subtitle: workouts[0].type.rawValue.capitalized)
        ]
        events.append(contentsOf: transactions.map {
            Event(timestamp: $0.date, type: .expense, title: "Expense", subtitle: "\($0.merchant) · $\($0.amount)")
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
