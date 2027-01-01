//
//  WidgetSnapshot.swift
//  MyLife (app and widgets)
//
//  What the widgets show, written by the app into the shared App Group
//  container: today's habits, last night's sleep, today's activity and
//  spending. Widgets only read it; marking a habit from a widget runs in the
//  app (see ToggleHabitIntent), which then writes a fresh snapshot.
//

import Foundation

nonisolated enum AppGroup {
    static let identifier = "group.com.aubarnes.MyLife"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
}

nonisolated struct WidgetSnapshot: Codable, Hashable {
    struct HabitItem: Codable, Hashable, Identifiable {
        let id: UUID
        let name: String
        /// "symbol" or "emoji".
        let iconKind: String
        let iconValue: String
        /// HabitColorToken raw value.
        let color: String
        var value: Double
        let target: Double
        let unit: String?
        /// "toggle", "increment" or "complete": what a tap does.
        let tap: String
        let isAutomatic: Bool
        /// Tapped in a widget and not confirmed by the server yet.
        var syncing: Bool? = nil

        var isDone: Bool { value >= target }
        var progress: Double { target > 0 ? min(value / target, 1) : 0 }

        /// Today's value after one tap (same rules as the Dashboard).
        var valueAfterTap: Double? {
            guard !isAutomatic else { return nil }
            switch tap {
            case "increment": return value < target ? value + 1 : 0
            case "complete": return isDone ? 0 : target
            default: return isDone ? 0 : 1
            }
        }

        var caption: String {
            if isAutomatic && tap == "toggle" { return isDone ? tr("Done") : tr("Auto") }
            switch tap {
            case "increment": return "\(Int(value))/\(Int(target))"
            case "complete":
                let f: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(0...1))) }
                return "\(f(value))/\(f(target))\(unit.map { " \($0)" } ?? "")"
            default: return isDone ? tr("Done") : tr("Tap")
            }
        }
    }

    struct Sleep: Codable, Hashable {
        let asleepMinutes: Int
        let score: Int
        let label: String
    }

    struct Activity: Codable, Hashable {
        let steps: Int
        let activeKcal: Int
    }

    struct Spending: Codable, Hashable {
        let todayMinor: Int
        let todayCount: Int
        let monthMinor: Int
        let currency: String
    }

    var updatedAt: Date
    /// The day these values are for; a snapshot from an earlier day shows as empty.
    var day: Date
    var habits: [HabitItem]
    var sleep: Sleep?
    var activity: Activity?
    var spending: Spending?

    /// The iPhone's language for Dawn, so the watch can follow it.
    var language: String?

    static let empty = WidgetSnapshot(updatedAt: .distantPast, day: .distantPast, habits: [], sleep: nil, activity: nil, spending: nil)

    var isToday: Bool { Calendar.current.isDateInToday(day) }

    /// Habits as of today: values from an earlier day reset to zero.
    var todaysHabits: [HabitItem] {
        isToday ? habits : habits.map { var h = $0; h.value = 0; return h }
    }

    var doneCount: Int { todaysHabits.filter(\.isDone).count }
    var habitsProgress: Double { habits.isEmpty ? 0 : Double(doneCount) / Double(habits.count) }
}

/// Reads and writes the snapshot in the App Group container.
nonisolated enum WidgetSnapshotStore {
    private static var fileURL: URL? { AppGroup.containerURL?.appending(path: "widget-snapshot.json") }

    static func load() -> WidgetSnapshot {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .empty }
        return snapshot
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let url = fileURL, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Changes one habit's value in the snapshot (shown right away, before the app catches up).
    static func setHabit(_ id: UUID, value: Double, syncing: Bool) {
        var snapshot = load()
        if !snapshot.isToday {
            snapshot.habits = snapshot.todaysHabits
            snapshot.day = Calendar.current.startOfDay(for: Date())
        }
        guard let i = snapshot.habits.firstIndex(where: { $0.id == id }) else { return }
        snapshot.habits[i].value = value
        snapshot.habits[i].syncing = syncing ? true : nil
        save(snapshot)
    }
}

/// Taps made in a widget that the app hasn't saved in its database yet.
nonisolated enum PendingHabitTaps {
    struct Tap: Codable, Hashable {
        let habitId: UUID
        let value: Double
        let day: Date
    }

    private static var fileURL: URL? { AppGroup.containerURL?.appending(path: "pending-habit-taps.json") }

    static func load() -> [Tap] {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Tap].self, from: data)) ?? []
    }

    static func append(_ tap: Tap) {
        guard let url = fileURL else { return }
        var taps = load()
        taps.removeAll { $0.habitId == tap.habitId && Calendar.current.isDate($0.day, inSameDayAs: tap.day) }
        taps.append(tap)
        if let data = try? JSONEncoder().encode(taps) { try? data.write(to: url, options: .atomic) }
    }

    static func clear() {
        guard let url = fileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

nonisolated enum WidgetKinds {
    static let habits = "MyLifeHabitsWidget"
    static let today = "MyLifeTodayWidget"
    static let lockScreen = "MyLifeLockScreenWidget"
}
