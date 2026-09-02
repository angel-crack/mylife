//
//  Habit.swift
//  MyLife
//

import Foundation

struct Habit: Identifiable, Codable, Hashable {
    let id: UUID
    let name: String
    let symbolName: String
    var isCompletedToday: Bool

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String,
        isCompletedToday: Bool = false
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.isCompletedToday = isCompletedToday
    }
}
