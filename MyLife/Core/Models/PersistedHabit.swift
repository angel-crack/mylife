//
//  PersistedHabit.swift
//  MyLife
//

import Foundation
import SwiftData

@Model
final class PersistedHabit {
    @Attribute(.unique) var id: UUID
    var name: String
    var descriptionText: String?
    var iconKind: String
    var iconValue: String
    var colorToken: String
    var direction: String
    var category: String
    var streakObjective: String
    var habitKind: String
    var metricTarget: Double?
    var metricUnit: String?
    var historyData: Data
    /// Automatic habits only (optional, so stores from before this field migrate on their own).
    var autoLinkData: Data?

    init(habit: Habit) {
        id = habit.id
        name = habit.name
        descriptionText = habit.descriptionText
        switch habit.icon {
        case .symbol(let value): iconKind = "symbol"; iconValue = value
        case .emoji(let value): iconKind = "emoji"; iconValue = value
        }
        colorToken = habit.colorToken.rawValue
        direction = habit.direction.rawValue
        category = habit.category.rawValue
        streakObjective = habit.streakObjective.rawValue
        switch habit.kind {
        case .boolean:
            habitKind = "boolean"
            metricTarget = nil
            metricUnit = nil
        case .metric(let target, let unit):
            habitKind = "metric"
            metricTarget = target
            metricUnit = unit
        }
        historyData = (try? JSONEncoder().encode(habit.history)) ?? Data()
        autoLinkData = habit.autoLink.flatMap { try? JSONEncoder().encode($0) }
    }

    var habit: Habit? {
        guard let iconColor = HabitColorToken(rawValue: colorToken),
              let habitDirection = HabitDirection(rawValue: direction),
              let habitCategory = HabitCategory(rawValue: category),
              let objective = StreakObjective(rawValue: streakObjective),
              let history = try? JSONDecoder().decode([HabitDayRecord].self, from: historyData) else { return nil }
        let icon: HabitIcon = iconKind == "emoji" ? .emoji(iconValue) : .symbol(iconValue)
        let kind: HabitKind
        if habitKind == "metric", let metricTarget, let metricUnit {
            kind = .metric(target: metricTarget, unit: metricUnit)
        } else {
            kind = .boolean
        }
        let autoLink = autoLinkData.flatMap { try? JSONDecoder().decode(AutoHabitLink.self, from: $0) }
        return Habit(id: id, name: name, descriptionText: descriptionText, icon: icon, colorToken: iconColor, direction: habitDirection, category: habitCategory, streakObjective: objective, kind: kind, history: history, autoLink: autoLink)
    }

    func update(from habit: Habit) {
        let updated = PersistedHabit(habit: habit)
        name = updated.name
        descriptionText = updated.descriptionText
        iconKind = updated.iconKind
        iconValue = updated.iconValue
        colorToken = updated.colorToken
        direction = updated.direction
        category = updated.category
        streakObjective = updated.streakObjective
        habitKind = updated.habitKind
        metricTarget = updated.metricTarget
        metricUnit = updated.metricUnit
        historyData = updated.historyData
        autoLinkData = updated.autoLinkData
    }
}

