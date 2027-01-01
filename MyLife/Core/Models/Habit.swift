//
//  Habit.swift
//  MyLife
//

import Foundation

/// Semantic color choice for a habit; mapped to an actual `Color` in the
/// presentation layer so this model stays free of UI framework imports.
enum HabitColorToken: String, CaseIterable, Hashable {
    case purple
    case amber
    case blue
    case red
    case green
    case teal
}

/// An SF Symbol or a user-typed emoji, rendered by `HabitIconView`.
enum HabitIcon: Hashable {
    case symbol(String)
    case emoji(String)
}

/// Whether the habit is something to build up or something to quit.
enum HabitDirection: String, CaseIterable, Identifiable, Hashable {
    case build
    case quit

    var id: String { rawValue }

    var label: String {
        switch self {
        case .build: return tr("Build")
        case .quit: return tr("Quit")
        }
    }
}

/// Grouping used to organize habits in future list/filter UI.
enum HabitCategory: String, CaseIterable, Identifiable, Hashable {
    case health
    case fitness
    case finance
    case mindfulness
    case productivity
    case other

    var id: String { rawValue }
    var label: String { trKnown(rawValue.capitalized) }
}

/// How often the user wants to maintain their streak.
enum StreakObjective: String, CaseIterable, Identifiable, Hashable {
    case none
    case daily
    case weekly
    case monthly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return tr("None")
        case .daily: return tr("Daily")
        case .weekly: return tr("Weekly")
        case .monthly: return tr("Monthly")
        }
    }
}

/// Whether a habit is a simple yes/no action or tracked against a numeric goal.
enum HabitKind: Hashable {
    case boolean
    case metric(target: Double, unit: String)
}

/// Links a habit to a Habit Store template that fills it automatically
/// (Apple Health, Money, Drives…). `settings` holds the template's knobs
/// (e.g. "hours": 8, "bedtime": 23).
nonisolated struct AutoHabitLink: Codable, Hashable {
    let templateId: String
    var settings: [String: Double]
}

/// A single day's recorded value for a habit (0/1 for boolean, a raw count for metric).
struct HabitDayRecord: Identifiable, Hashable, Codable {
    let id = UUID()
    let date: Date
    var value: Double

    init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(Date.self, forKey: .date)
        value = try container.decode(Double.self, forKey: .value)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(date, forKey: .date)
        try container.encode(value, forKey: .value)
    }
}

struct Habit: Identifiable, Hashable {
    let id: UUID
    let name: String
    let descriptionText: String?
    let icon: HabitIcon
    let colorToken: HabitColorToken
    let direction: HabitDirection
    let category: HabitCategory
    let streakObjective: StreakObjective
    let kind: HabitKind
    /// Daily record history, oldest first, with the last entry representing today.
    var history: [HabitDayRecord]
    /// Set for automatic habits: filled from data, not by tapping.
    let autoLink: AutoHabitLink?

    init(
        id: UUID = UUID(),
        name: String,
        descriptionText: String? = nil,
        icon: HabitIcon,
        colorToken: HabitColorToken,
        direction: HabitDirection = .build,
        category: HabitCategory = .other,
        streakObjective: StreakObjective = .none,
        kind: HabitKind,
        history: [HabitDayRecord],
        autoLink: AutoHabitLink? = nil
    ) {
        self.id = id
        self.name = name
        self.descriptionText = descriptionText
        self.icon = icon
        self.colorToken = colorToken
        self.direction = direction
        self.category = category
        self.streakObjective = streakObjective
        self.kind = kind
        self.history = history
        self.autoLink = autoLink
    }

    var isAutomatic: Bool { autoLink != nil }

    var todayValue: Double {
        get { history.last?.value ?? 0 }
        set {
            guard !history.isEmpty else { return }
            history[history.count - 1].value = newValue
        }
    }

    var isCompletedToday: Bool {
        switch kind {
        case .boolean: return todayValue >= 1
        case .metric(let target, _): return todayValue >= target
        }
    }

    /// 0...1 completion ratio for today, used to drive ring/heatmap coloring.
    var progressToday: Double {
        completionRatio(for: todayValue)
    }

    func completionRatio(for record: HabitDayRecord) -> Double {
        completionRatio(for: record.value)
    }

    private func completionRatio(for value: Double) -> Double {
        switch kind {
        case .boolean: return value >= 1 ? 1 : 0
        case .metric(let target, _): return target > 0 ? min(value / target, 1) : 0
        }
    }
}


/// What a single tap on a habit does on the Dashboard.
enum HabitTapBehavior {
    /// Yes/no: done ↔ not done.
    case toggle
    /// Small whole-number goals (8 glasses): +1 per tap, up to the target.
    case increment
    /// Time or large amounts (30 min, 8,000 steps): one tap completes, another clears.
    case complete
}

extension Habit {
    var tapBehavior: HabitTapBehavior {
        switch kind {
        case .boolean:
            return .toggle
        case .metric(let target, let unit):
            let timeUnits: Set<String> = ["s", "sec", "secs", "second", "seconds", "min", "mins", "minute", "minutes", "h", "hr", "hrs", "hour", "hours"]
            if timeUnits.contains(unit.lowercased().trimmingCharacters(in: .whitespaces)) { return .complete }
            return target <= 20 && target.rounded() == target ? .increment : .complete
        }
    }

    var target: Double {
        if case .metric(let target, _) = kind { return target }
        return 1
    }

    var unit: String? {
        if case .metric(_, let unit) = kind { return unit }
        return nil
    }

    var isTimeBased: Bool {
        tapBehavior == .complete && ["s", "sec", "secs", "second", "seconds", "min", "mins", "minute", "minutes", "h", "hr", "hrs", "hour", "hours"].contains(unit?.lowercased() ?? "")
    }
}

extension Habit {
    /// The history extended with empty days up to today. Histories are created
    /// with the habit and don't grow by themselves, so without this "today"
    /// would still be the day the habit was created.
    func rolledForward(to now: Date = Date(), calendar: Calendar = .current) -> Habit {
        let today = calendar.startOfDay(for: now)
        var habit = self
        guard let last = history.last.map({ calendar.startOfDay(for: $0.date) }) else {
            habit.history = [HabitDayRecord(date: today, value: 0)]
            return habit
        }
        guard last < today else { return self }
        var day = last
        while day < today {
            day = calendar.date(byAdding: .day, value: 1, to: day)!
            habit.history.append(HabitDayRecord(date: day, value: 0))
        }
        return habit
    }
}
