//
//  AutoHabitCatalog.swift
//  MyLife
//
//  The Habit Store: templates for habits that fill themselves from data.
//  Each template names its data source and turns that source's daily data
//  into the habit's daily value. Adding a source later (e.g. reading stats
//  from an e-reader through Negentropix) is one more `AutoHabitSource` and
//  one more template.
//

import Foundation

enum AutoHabitSource: String, CaseIterable, Identifiable {
    case appleHealth, money, drives, negentropix

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appleHealth: "Apple Health"
        case .money: tr("Money")
        case .drives: tr("Drives")
        case .negentropix: "Negentropix"
        }
    }

    var symbol: String {
        switch self {
        case .appleHealth: "heart.fill"
        case .money: "dollarsign.circle.fill"
        case .drives: "car.fill"
        case .negentropix: "server.rack"
        }
    }
}

/// One adjustable knob of a template (a goal, a limit, a time).
struct AutoHabitSetting: Identifiable {
    enum Format { case number(unit: String, decimals: Int), timeOfDay, money }

    let key: String
    let label: String
    let range: ClosedRange<Double>
    let step: Double
    let defaultValue: Double
    let format: Format

    var id: String { key }

    func text(_ value: Double) -> String {
        switch format {
        case .number(let unit, let decimals):
            return "\(value.formatted(.number.precision(.fractionLength(decimals)))) \(unit)"
        case .timeOfDay:
            // Hours after midnight; values past 24 are early morning (25 = 1:00).
            let minutes = Int((value * 60).rounded()) % (24 * 60)
            var c = DateComponents()
            c.hour = minutes / 60
            c.minute = minutes % 60
            return (Calendar.current.date(from: c) ?? Date()).formatted(date: .omitted, time: .shortened)
        case .money:
            return MoneyStore.format(Decimal(value), currency: "COP")
        }
    }
}

struct AutoHabitTemplate: Identifiable {
    let id: String
    let source: AutoHabitSource
    let title: String
    let summary: String
    let symbol: String
    let color: HabitColorToken
    let category: HabitCategory
    let direction: HabitDirection
    let settings: [AutoHabitSetting]
    /// Not available yet (shown in the store as "Coming soon").
    var comingSoon = false
    /// The habit's goal shape for the given settings.
    let kind: ([String: Double]) -> HabitKind
    /// Suggested name, e.g. "Sleep 8 h".
    let name: ([String: Double]) -> String

    func value(_ key: String, in settings: [String: Double]) -> Double {
        settings[key] ?? self.settings.first { $0.key == key }?.defaultValue ?? 0
    }

    var defaultSettings: [String: Double] {
        Dictionary(uniqueKeysWithValues: settings.map { ($0.key, $0.defaultValue) })
    }
}

enum AutoHabitCatalog {
    static let all: [AutoHabitTemplate] = [
        AutoHabitTemplate(
            id: "health.sleepDuration", source: .appleHealth, title: tr("Sleep enough"),
            summary: tr("Hours asleep each night, from your Apple Watch or iPhone sleep data."),
            symbol: "bed.double.fill", color: .purple, category: .health, direction: .build,
            settings: [.init(key: "hours", label: tr("Goal"), range: 5...10, step: 0.5, defaultValue: 8, format: .number(unit: "h", decimals: 1))],
            kind: { .metric(target: $0["hours"] ?? 8, unit: "h") },
            name: { tr("Sleep \(($0["hours"] ?? 8).formatted()) h") }
        ),
        AutoHabitTemplate(
            id: "health.bedtime", source: .appleHealth, title: tr("Go to bed on time"),
            summary: tr("Done when you fall asleep before your bedtime."),
            symbol: "moon.stars.fill", color: .blue, category: .health, direction: .build,
            settings: [.init(key: "bedtime", label: tr("Asleep by"), range: 20...26, step: 0.25, defaultValue: 23, format: .timeOfDay)],
            kind: { _ in .boolean },
            name: { tr("Asleep by \(AutoHabitCatalog.template("health.bedtime")!.settings[0].text($0["bedtime"] ?? 23))") }
        ),
        AutoHabitTemplate(
            id: "health.steps", source: .appleHealth, title: tr("Daily steps"),
            summary: tr("Steps counted by your iPhone and Apple Watch."),
            symbol: "figure.walk", color: .green, category: .fitness, direction: .build,
            settings: [.init(key: "steps", label: tr("Goal"), range: 2_000...20_000, step: 500, defaultValue: 8_000, format: .number(unit: "steps", decimals: 0))],
            kind: { .metric(target: $0["steps"] ?? 8_000, unit: "steps") },
            name: { tr("\(Int($0["steps"] ?? 8_000).formatted()) steps") }
        ),
        AutoHabitTemplate(
            id: "health.activeEnergy", source: .appleHealth, title: tr("Burn active calories"),
            summary: tr("Active energy from Apple Health (your Move ring)."),
            symbol: "flame.fill", color: .amber, category: .fitness, direction: .build,
            settings: [.init(key: "kcal", label: tr("Goal"), range: 100...1_500, step: 50, defaultValue: 400, format: .number(unit: "kcal", decimals: 0))],
            kind: { .metric(target: $0["kcal"] ?? 400, unit: "kcal") },
            name: { tr("Burn \(Int($0["kcal"] ?? 400)) kcal") }
        ),
        AutoHabitTemplate(
            id: "health.exercise", source: .appleHealth, title: tr("Exercise minutes"),
            summary: tr("Minutes of brisk activity (your Exercise ring)."),
            symbol: "figure.run", color: .teal, category: .fitness, direction: .build,
            settings: [.init(key: "minutes", label: tr("Goal"), range: 10...120, step: 5, defaultValue: 30, format: .number(unit: "min", decimals: 0))],
            kind: { .metric(target: $0["minutes"] ?? 30, unit: "min") },
            name: { tr("Exercise \(Int($0["minutes"] ?? 30)) min") }
        ),
        AutoHabitTemplate(
            id: "health.distance", source: .appleHealth, title: tr("Walk or run a distance"),
            summary: tr("Walking and running distance from Apple Health."),
            symbol: "map.fill", color: .green, category: .fitness, direction: .build,
            settings: [.init(key: "km", label: tr("Goal"), range: 1...20, step: 0.5, defaultValue: 5, format: .number(unit: "km", decimals: 1))],
            kind: { .metric(target: $0["km"] ?? 5, unit: "km") },
            name: { tr("Walk \(($0["km"] ?? 5).formatted()) km") }
        ),
        AutoHabitTemplate(
            id: "money.dailyLimit", source: .money, title: tr("Stay under a daily budget"),
            summary: tr("Done when what you spend in the day (bank messages and cash) stays under the limit."),
            symbol: "banknote.fill", color: .amber, category: .finance, direction: .quit,
            settings: [.init(key: "limit", label: tr("Daily limit"), range: 10_000...500_000, step: 10_000, defaultValue: 100_000, format: .money)],
            kind: { _ in .boolean },
            name: { tr("Spend under \(AutoHabitCatalog.template("money.dailyLimit")!.settings[0].text($0["limit"] ?? 100_000))") }
        ),
        AutoHabitTemplate(
            id: "drives.dailyLimit", source: .drives, title: tr("Drive less"),
            summary: tr("Done when your time driving in the day stays under the limit."),
            symbol: "car.fill", color: .red, category: .other, direction: .quit,
            settings: [.init(key: "minutes", label: tr("Max per day"), range: 15...240, step: 15, defaultValue: 60, format: .number(unit: "min", decimals: 0))],
            kind: { _ in .boolean },
            name: { tr("Drive under \(Int($0["minutes"] ?? 60)) min") }
        ),
        AutoHabitTemplate(
            id: "negentropix.reading", source: .negentropix, title: tr("Daily reading"),
            summary: tr("Minutes read on your e-reader (X4 Pro), sent through eink.negentropix.app. Pages turned count only while you read."),
            symbol: "book.fill", color: .purple, category: .mindfulness, direction: .build,
            settings: [.init(key: "minutes", label: tr("Goal"), range: 5...120, step: 5, defaultValue: 30, format: .number(unit: "min", decimals: 0))],
            kind: { .metric(target: $0["minutes"] ?? 30, unit: "min") },
            name: { tr("Read \(Int($0["minutes"] ?? 30)) min") }
        ),
        AutoHabitTemplate(
            id: "negentropix.tasks", source: .negentropix, title: tr("Close your work items"),
            summary: tr("Work items you finish in Negentropix each day."),
            symbol: "checklist", color: .blue, category: .productivity, direction: .build,
            settings: [.init(key: "items", label: tr("Goal"), range: 1...20, step: 1, defaultValue: 3, format: .number(unit: "items", decimals: 0))],
            comingSoon: true,
            kind: { .metric(target: $0["items"] ?? 3, unit: "items") },
            name: { tr("Close \(Int($0["items"] ?? 3)) items") }
        ),
    ]

    static func template(_ id: String) -> AutoHabitTemplate? { all.first { $0.id == id } }
}
