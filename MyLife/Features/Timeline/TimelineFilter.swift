//
//  TimelineFilter.swift
//  MyLife
//
//  Event kinds (with their color) and what the Timeline shows.
//

import SwiftUI

/// Event types grouped the way the Timeline colors and filters them.
enum EventKind: String, CaseIterable, Identifiable {
    case sleep, drives, places, money, habits, workouts, messages

    var id: String { rawValue }

    init(_ type: EventType) {
        switch type {
        case .sleepStarted, .sleepEnded: self = .sleep
        case .tripStarted, .tripEnded: self = .drives
        case .arrivedAtPlace, .leftPlace, .locationChanged: self = .places
        case .expenseDetected: self = .money
        case .habitCompleted: self = .habits
        case .workoutStarted, .workoutEnded: self = .workouts
        case .messageReceived: self = .messages
        }
    }

    var label: String {
        switch self {
        case .sleep: tr("Sleep")
        case .drives: tr("Drives")
        case .places: tr("Places")
        case .money: tr("Money")
        case .habits: tr("Habits")
        case .workouts: tr("Exercise")
        case .messages: tr("Messages")
        }
    }

    var symbol: String {
        switch self {
        case .sleep: "moon.zzz.fill"
        case .drives: "car.fill"
        case .places: "mappin.circle.fill"
        case .money: "creditcard.fill"
        case .habits: "checkmark.circle.fill"
        case .workouts: "figure.run"
        case .messages: "message.fill"
        }
    }

    var color: Color {
        switch self {
        case .sleep: .indigo
        case .drives: .blue
        case .places: .teal
        case .money: .orange
        case .habits: .pink
        case .workouts: .green
        case .messages: .gray
        }
    }
}

extension EventType {
    var kind: EventKind { EventKind(self) }
}

enum TimelinePeriod: Hashable {
    case today, last3Days, last7Days, last30Days, all
    case custom(from: Date, to: Date)

    static let presets: [TimelinePeriod] = [.today, .last3Days, .last7Days, .last30Days, .all]

    var label: String {
        switch self {
        case .today: tr("Today")
        case .last3Days: tr("Last 3 days")
        case .last7Days: tr("Last 7 days")
        case .last30Days: tr("Last 30 days")
        case .all: tr("All time")
        case .custom(let from, let to):
            "\(from.formatted(.dateTime.day().month(.abbreviated))) – \(to.formatted(.dateTime.day().month(.abbreviated)))"
        }
    }

    func contains(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now)
        func daysBack(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -(n - 1), to: today)! }
        switch self {
        case .today: return date >= today
        case .last3Days: return date >= daysBack(3)
        case .last7Days: return date >= daysBack(7)
        case .last30Days: return date >= daysBack(30)
        case .all: return true
        case .custom(let from, let to):
            let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: to))!
            return date >= calendar.startOfDay(for: from) && date < end
        }
    }
}

struct TimelineFilter: Equatable {
    var period: TimelinePeriod = .last3Days
    /// Empty = every kind.
    var kinds: Set<EventKind> = []
    /// Sample events seeded on first launch (source "Mock").
    var showSampleData = false
    var newestDayFirst = true

    func matches(_ event: Event) -> Bool {
        if !showSampleData, event.isSample { return false }
        if !kinds.isEmpty, !kinds.contains(event.type.kind) { return false }
        return period.contains(event.timestamp)
    }
}
