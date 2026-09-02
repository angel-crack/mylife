//
//  Habit.swift
//  MyLife
//

import Foundation

/// Semantic color choice for a habit; mapped to an actual `Color` in the
/// presentation layer so this model stays free of UI framework imports.
enum HabitColorToken: String, Codable, CaseIterable, Hashable {
    case purple
    case amber
    case blue
    case red
    case green
    case teal
}

struct Habit: Identifiable, Codable, Hashable {
    let id: UUID
    let name: String
    let symbolName: String
    let colorToken: HabitColorToken
    /// Completion history, oldest first, with the last entry representing today.
    var recentCompletions: [Bool]

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String,
        colorToken: HabitColorToken,
        recentCompletions: [Bool]
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorToken = colorToken
        self.recentCompletions = recentCompletions
    }

    var isCompletedToday: Bool {
        get { recentCompletions.last ?? false }
        set {
            guard !recentCompletions.isEmpty else { return }
            recentCompletions[recentCompletions.count - 1] = newValue
        }
    }
}

