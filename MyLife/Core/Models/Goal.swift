//
//  Goal.swift
//  MyLife
//

import Foundation

struct Goal: Identifiable, Codable, Hashable {
    let id: UUID
    let title: String
    let unit: String
    let targetValue: Double
    var currentValue: Double

    init(
        id: UUID = UUID(),
        title: String,
        unit: String,
        targetValue: Double,
        currentValue: Double = 0
    ) {
        self.id = id
        self.title = title
        self.unit = unit
        self.targetValue = targetValue
        self.currentValue = currentValue
    }

    var progress: Double {
        guard targetValue > 0 else { return 0 }
        return min(currentValue / targetValue, 1)
    }
}
