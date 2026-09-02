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

/// Whether a habit is a simple yes/no action or tracked against a numeric goal.
enum HabitKind: Hashable {
    case boolean
    case metric(target: Double, unit: String)
}

/// A single day's recorded value for a habit (0/1 for boolean, a raw count for metric).
struct HabitDayRecord: Identifiable, Hashable {
    let id = UUID()
    let date: Date
    var value: Double
}

struct Habit: Identifiable, Hashable {
    let id: UUID
    let name: String
    let symbolName: String
    let colorToken: HabitColorToken
    let kind: HabitKind
    /// Daily record history, oldest first, with the last entry representing today.
    var history: [HabitDayRecord]

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String,
        colorToken: HabitColorToken,
        kind: HabitKind,
        history: [HabitDayRecord]
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorToken = colorToken
        self.kind = kind
        self.history = history
    }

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

