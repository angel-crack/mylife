//
//  SleepSession.swift
//  MyLife
//

import Foundation

struct SleepSession: Identifiable, Codable, Hashable {
    let id: UUID
    let startDate: Date
    let endDate: Date

    init(id: UUID = UUID(), startDate: Date, endDate: Date) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
    }

    var duration: TimeInterval {
        endDate.timeIntervalSince(startDate)
    }
}
